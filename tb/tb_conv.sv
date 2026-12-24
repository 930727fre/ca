`timescale 1ns/1ps
// tb_CONV_TOP：CONV_TOP 的 testbench，用 cat224.bmp 跑 VGG-16 的 conv1_1 和 conv1_2。
// 平行度在編譯時決定：-DICP=<n> -DOCP=<n>（預設 4、4，等於原本 HW5 的設計）。
//   - 所有記憶體都在這裡：補零後的輸入、weight、bias、partial sum、輸出
//   - 輸入在 clock 負緣改變，DUT 在正緣取樣，避免 race
//   - 自我檢查：抽查 dout 的完整 36 bit，和行為級的卷積結果比對
//   - 統計執行 cycle 數和各種記憶體存取次數
//   - 輸出 layer1/cat_VGG<n>.bmp 和 layer2/conv2_cat_VGG<n>.bmp（n = 0..63）
//
// 執行時參數（plusargs）
//   +DATA=<dir>        放 cat224.bmp 和 *_hex.txt 的資料夾（預設 ../../data）
//   +L1_OCH=<n>        layer 1 要跑幾個輸出 channel（OCP 的倍數，預設 64 = 全部）
//   +L2_OCH=<n>        layer 2 同上（預設 64；layer 1 沒跑完整就不跑 layer 2）
//   +CHECK_STEP=<n>    每 n 個輸出值抽查 1 個（預設 61；設 1 = 全查，很慢）
//   +STALL             隨機插入 in_valid=0 的空檔，測試中途停頓
//   +ONLY_LAYER=<1|2> +ONLY_GROUP=<g>   只跑某一層的某一組輸出（OCP 張圖）
//   +L1_BMP=<dir>      配合 ONLY_LAYER=2：layer 2 的輸入改讀這個資料夾裡的 64 張 layer-1 圖
//   +PROGRESS=<rows>   每推入 <rows> 列像素就印一次進度（gate-level 模擬很慢時用）
// 巨集：NETLIST（DUT 換成 Yosys 合成出的 gate-level netlist）、VCD（輸出波形）
`ifndef ICP
`define ICP 4
`endif
`ifndef OCP
`define OCP 4
`endif
`ifndef PERIOD
`define PERIOD 2.0
`endif

module tb_CONV_TOP;
    localparam W    = 224;              // 影像寬高
    localparam PADW = 226;              // 補零後寬高
    localparam NPIX = W*W;              // 每張輸出 50176 個像素
    localparam NPAD = PADW*PADW;        // 每個 pass 推入 51076 個像素
    localparam ICP  = `ICP;
    localparam OCP  = `OCP;

    // ================================================================ DUT 的接線
    reg             clk, rst_n, start, first, last, in_valid;
    reg  [ICP*9-1:0]        din;
    reg  [OCP*ICP*9*16-1:0] weight;
    reg  [OCP*16-1:0]       bias;
    reg  [OCP*36-1:0]       psum_in;
    wire            psum_rd, out_valid;
    wire [15:0]     psum_addr, out_addr;
    wire [OCP*36-1:0]       dout;

`ifdef NETLIST
    // Yosys 合成出的 netlist：parameter 已經固定在電路裡，不用再傳
    CONV_TOP u_dut (
`else
    CONV_TOP #(.ICP(ICP), .OCP(OCP)) u_dut (
`endif
        .clk(clk), .rst_n(rst_n), .start(start), .first(first), .last(last),
        .in_valid(in_valid), .din(din), .weight(weight), .bias(bias),
        .psum_rd(psum_rd), .psum_addr(psum_addr), .psum_in(psum_in),
        .out_valid(out_valid), .out_addr(out_addr), .dout(dout)
    );

    // 時脈：一開始先給初值，再每半個週期反相
    initial clk = 1'b0;
    always #(`PERIOD/2.0) clk = ~clk;

`ifdef VCD
    initial begin                       // 需要看波形時才開，完整模擬的波形檔會非常大
        $dumpfile("CONV_TOP.vcd");
        $dumpvars(1, u_dut);
    end
`endif

    // ================================================================ 記憶體
    reg        [7:0]  bmp   [0:150581];       // BMP 檔：54 byte 檔頭 + 224*224*3
    reg signed [15:0] k1    [0:1727];         // conv1_1 的 kernel：64 輸出 x 3 輸入 x 9
    reg signed [15:0] b1    [0:63];           // conv1_1 的 bias
    reg signed [15:0] k2    [0:36863];        // conv1_2 的 kernel：64 輸出 x 64 輸入 x 9
    reg signed [15:0] b2    [0:63];           // conv1_2 的 bias
    reg signed [8:0]  pad   [0:64*NPAD-1];    // 目前這一層補零後的輸入，{符號 0, 8 bit}
    reg        [7:0]  ofmap [0:64*NPIX-1];    // 目前這一層的 8-bit 輸出
    reg        [OCP*36-1:0] psum [0:NPIX-1];  // OCP 個輸出 channel 的 partial sum

    // ================================================================ 統計
    integer cyc, cyc0, checked, errors;
    integer n_in, n_wgt, n_bias, n_prd, n_pwr, n_out;     // 各種記憶體存取次數
    integer tot_err, tot_chk;
    always @(posedge clk) cyc = cyc + 1;      // 數 cycle

    // ================================================================ 執行狀態
    integer layer, ich_n, og, ig;             // 第幾層、輸入 channel 數、輸出組 og、輸入組 ig
    integer l1_och, l2_och, check_step, stall, seed, n_pass, progress;
    integer only_layer, only_group;
    integer out_cnt;                          // 這個 pass 已經收到幾個輸出
    reg [1023:0] datadir, l1dir;

    // 取目前這一層的 weight / bias
    function signed [15:0] get_k(input integer idx);
        get_k = (layer == 1) ? k1[idx] : k2[idx];
    endfunction
    function signed [15:0] get_b(input integer idx);
        get_b = (layer == 1) ? b1[idx] : b2[idx];
    endfunction

    // 行為級的參考答案：輸出 channel oc 在像素位址 a 的完整 36-bit 結果（含 bias 與 ReLU）
    function signed [35:0] ref_conv(input integer oc, input integer a);
        integer c, i, j, y, x;
        reg signed [35:0] s, p, q;
        begin
            y = a / W;                        // 位址換成列、行
            x = a % W;
            s = get_b(oc);                    // 從 bias 開始加
            for (c = 0; c < ich_n; c = c + 1)             // 每個輸入 channel
                for (i = 0; i < 3; i = i + 1)             // 3x3 視窗的每一列
                    for (j = 0; j < 3; j = j + 1) begin   // 3x3 視窗的每一行
                        p = pad[c*NPAD + (y+i)*PADW + (x+j)];
                        q = get_k((oc*ich_n + c)*9 + i*3 + j);
                        s = s + p*q;
                    end
            ref_conv = (s < 0) ? 36'sd0 : s;  // ReLU
        end
    endfunction

    // ================================================================ partial sum 讀取埠
    // DUT 要 partial sum 時（psum_rd=1），在負緣把它放到 psum_in，下一個正緣 DUT 取樣
    always @(negedge clk)
        if (psum_rd === 1'b1) begin
            psum_in = psum[psum_addr];
            n_prd   = n_prd + OCP;
        end

    // ================================================================ 輸出埠
    integer o, oc;
    reg signed [35:0] val, exp;
    always @(negedge clk)
        if (out_valid === 1'b1) begin
            if (out_addr !== out_cnt[15:0]) begin         // 位址必須依序 0, 1, 2, ...
                errors = errors + 1;
                if (errors <= 10) $display("ERROR: out_addr=%0d, expected %0d", out_addr, out_cnt);
            end
            if (!last) begin                              // 中間的 pass：存回 partial sum
                psum[out_addr] = dout;
                n_pwr = n_pwr + OCP;
            end
            else begin                                    // 最後一個 pass：存成 8-bit 圖片並抽查
                for (o = 0; o < OCP; o = o + 1) begin
                    val = dout[o*36 +: 36];
                    oc  = og*OCP + o;
                    // 取 8 bit：layer 1 取 [11:4]，layer 2 取 [14:7]（作業規定的量化方式）
                    ofmap[oc*NPIX + out_addr] = (layer == 1) ? val[11:4] : val[14:7];
                    if ((out_cnt*OCP + o) % check_step == 0) begin
                        exp     = ref_conv(oc, out_cnt);
                        checked = checked + 1;
                        if (val !== exp) begin
                            errors = errors + 1;
                            if (errors <= 10)
                                $display("ERROR: layer%0d och=%0d addr=%0d dout=%0d expected=%0d",
                                         layer, oc, out_cnt, val, exp);
                        end
                    end
                end
                n_out = n_out + OCP;
            end
            out_cnt = out_cnt + 1;
        end

    // ================================================================ 跑一個 pass
    integer c, k, n, t;
    task run_pass;
        begin
            // 設定這個 pass 的 weight / bias / first / last，整個 pass 都不變
            @(negedge clk);
            weight = 0;
            for (t = 0; t < OCP; t = t + 1)               // 每個輸出 channel
                for (c = 0; c < ICP; c = c + 1)           // 每個輸入 channel
                    if (ig*ICP + c < ich_n)               // 超出實際 channel 數的部分維持 0
                        for (k = 0; k < 9; k = k + 1) begin
                            weight[((t*ICP + c)*9 + k)*16 +: 16] =
                                get_k(((og*OCP + t)*ich_n + ig*ICP + c)*9 + k);
                            n_wgt = n_wgt + 1;
                        end
            first = (ig == 0);                            // 第一組輸入 channel
            last  = ((ig + 1)*ICP >= ich_n);              // 最後一組輸入 channel
            if (last)
                for (t = 0; t < OCP; t = t + 1) begin
                    bias[t*16 +: 16] = get_b(og*OCP + t);
                    n_bias = n_bias + 1;
                end
            out_cnt = 0;
            start   = 1'b1;                               // 給 DUT 一個 start 脈衝
            @(negedge clk);
            start   = 1'b0;
            n_pass = n_pass + 1;
            // 串流補零後的影像：每個 cycle 推入一個像素位置的 ICP 個 channel
            n = 0;
            while (n < NPAD) begin
                if (stall != 0 && ($random(seed) & 3) == 0) begin   // +STALL：隨機停一拍
                    in_valid = 1'b0;
                    din      = 'hx;
                end
                else begin
                    in_valid = 1'b1;
                    din      = 0;
                    for (c = 0; c < ICP; c = c + 1)
                        if (ig*ICP + c < ich_n) begin
                            din[c*9 +: 9] = pad[(ig*ICP + c)*NPAD + n];
                            n_in = n_in + 1;
                        end
                    n = n + 1;
                    if (progress > 0 && n % (PADW*progress) == 0) begin   // +PROGRESS：定期回報
                        $display("  layer%0d group %0d pass %0d: row %0d/%0d",
                                 layer, og, ig + 1, n / PADW, PADW);
                        $fflush;
                    end
                end
                @(negedge clk);
            end
            in_valid = 1'b0;
            // 等 pipeline 把最後的輸出吐完。out_cnt 在負緣改變，所以在正緣檢查，cycle 數才不會有 race
            while (out_cnt < NPIX) @(posedge clk);
            #0.1;
        end
    endtask

    // ================================================================ 跑一層
    task run_layer(input integer g_first, input integer groups);
        begin
            n_in = 0; n_wgt = 0; n_bias = 0; n_prd = 0; n_pwr = 0; n_out = 0;
            checked = 0; errors = 0; n_pass = 0;
            cyc0 = cyc;
            for (og = g_first; og < g_first + groups; og = og + 1) begin   // 每一組輸出 channel
                for (ig = 0; ig*ICP < ich_n; ig = ig + 1) begin           // 每一組輸入 channel = 一個 pass
                    run_pass;
                    if (only_layer != 0) begin
                        $display("layer%0d group %0d: pass %0d/%0d done", layer, og, ig + 1,
                                 (ich_n + ICP - 1) / ICP);
                        $fflush;
                    end
                end
                $display("layer%0d: output group %0d/%0d done, cycle %0d, errors %0d",
                         layer, og-g_first+1, groups, cyc - cyc0, errors);
                $fflush;                                  // 讓 Python 能即時看到進度
            end
            $display("---------------- layer %0d (%0d of 64 output channels, ICP=%0d OCP=%0d) ----------------",
                     layer, groups*OCP, ICP, OCP);
            $display("cycles               : %0d", cyc - cyc0);
            $display("input  pixel reads   : %0d", n_in);
            $display("weight reads         : %0d", n_wgt);
            $display("bias   reads         : %0d", n_bias);
            $display("partial-sum reads    : %0d", n_prd);
            $display("partial-sum writes   : %0d", n_pwr);
            $display("final output writes  : %0d", n_out);
            $display("total memory accesses: %0d", n_in + n_wgt + n_bias + n_prd + n_pwr + n_out);
            $display("checked / errors     : %0d / %0d", checked, errors);
            // 給 Python 腳本解析用的一行
            $display("STAT layer=%0d icp=%0d ocp=%0d och=%0d passes=%0d cycles=%0d in=%0d wgt=%0d bias=%0d prd=%0d pwr=%0d out=%0d checked=%0d errors=%0d",
                     layer, ICP, OCP, groups*OCP, n_pass, cyc - cyc0, n_in, n_wgt, n_bias, n_prd, n_pwr, n_out, checked, errors);
            $fflush;
            tot_err = tot_err + errors;
            tot_chk = tot_chk + checked;
        end
    endtask

    // ================================================================ 補零
    integer h, w, ch;
    task pad_image;      // BMP 由下往上存、順序是 B,G,R；channel 0 = B
        for (ch = 0; ch < 3; ch = ch + 1)
            for (h = 0; h < PADW; h = h + 1)
                for (w = 0; w < PADW; w = w + 1)
                    if (h == 0 || h == PADW-1 || w == 0 || w == PADW-1)
                        pad[ch*NPAD + h*PADW + w] = 9'd0;                 // 外圍一圈補 0
                    else
                        pad[ch*NPAD + h*PADW + w] = {1'b0, bmp[54 + ((W-h)*W + (w-1))*3 + ch]};
    endtask

    task pad_ofmap;      // layer 1 的輸出 -> layer 2 的輸入
        for (ch = 0; ch < 64; ch = ch + 1)
            for (h = 0; h < PADW; h = h + 1)
                for (w = 0; w < PADW; w = w + 1)
                    if (h == 0 || h == PADW-1 || w == 0 || w == PADW-1)
                        pad[ch*NPAD + h*PADW + w] = 9'd0;
                    else
                        pad[ch*NPAD + h*PADW + w] = {1'b0, ofmap[ch*NPIX + (h-1)*W + (w-1)]};
    endtask

    // ================================================================ 輸出 BMP（24-bit 灰階）
    integer fd, m, r, q;
    reg [255:0] fname;
    reg [7:0]   px;
    task write_bmps(input integer ch0, input integer n_ch);
        for (m = ch0; m < ch0 + n_ch; m = m + 1) begin
            if (layer == 1) $sformat(fname, "layer1/cat_VGG%0d.bmp", m);
            else            $sformat(fname, "layer2/conv2_cat_VGG%0d.bmp", m);
            fd = $fopen(fname, "wb");
            if (fd == 0) begin
                $display("ERROR: cannot open %0s (create layer1/ and layer2/ first)", fname);
                $finish;
            end
            for (q = 0; q < 54; q = q + 1) $fwrite(fd, "%c", bmp[q]);     // 沿用輸入圖的檔頭
            for (r = W-1; r >= 0; r = r - 1)                              // BMP 由最下面一列開始寫
                for (q = 0; q < W; q = q + 1) begin
                    px = ofmap[m*NPIX + r*W + q];
                    $fwrite(fd, "%c%c%c", px, px, px);                    // R=G=B，灰階
                end
            $fclose(fd);
        end
    endtask

    // ================================================================ 讀回 layer-1 的圖（只跑 layer 2 時用）
    integer fin, got;
    reg [1023:0] path;
    reg [7:0] tmpb [0:150581];
    task read_l1_bmps;
        for (m = 0; m < 64; m = m + 1) begin
            $sformat(path, "%0s/cat_VGG%0d.bmp", l1dir, m);
            fin = $fopen(path, "rb");
            if (fin == 0) begin $display("ERROR: cannot open %0s", path); $finish; end
            got = $fread(tmpb, fin);
            $fclose(fin);
            if (got != 150582) begin $display("ERROR: read %0d bytes of %0s", got, path); $finish; end
            for (r = 0; r < W; r = r + 1)
                for (q = 0; q < W; q = q + 1)
                    ofmap[m*NPIX + r*W + q] = tmpb[54 + ((W-1-r)*W + q)*3];
        end
    endtask

    // ================================================================ 主流程
    initial begin
        // 讀執行時參數
        if (!$value$plusargs("DATA=%s", datadir))         datadir    = "../../data";
        if (!$value$plusargs("L1_OCH=%d", l1_och))        l1_och     = 64;
        if (!$value$plusargs("L2_OCH=%d", l2_och))        l2_och     = 64;
        if (!$value$plusargs("CHECK_STEP=%d", check_step)) check_step = 61;
        if (!$value$plusargs("ONLY_LAYER=%d", only_layer)) only_layer = 0;
        if (!$value$plusargs("ONLY_GROUP=%d", only_group)) only_group = 0;
        if (!$value$plusargs("L1_BMP=%s", l1dir))          l1dir      = "layer1";
        if (!$value$plusargs("PROGRESS=%d", progress))     progress   = 0;
        stall = $test$plusargs("STALL") ? 1 : 0;
        seed  = 1;
        cyc = 0; tot_err = 0; tot_chk = 0; out_cnt = 0;

        // 讀輸入圖片和 weight / bias
        $sformat(path, "%0s/cat224.bmp", datadir);
        fin = $fopen(path, "rb");
        if (fin == 0) begin $display("ERROR: cannot open %0s", path); $finish; end
        got = $fread(bmp, fin);
        $fclose(fin);
        if (got != 150582) begin $display("ERROR: read %0d bytes of cat224.bmp", got); $finish; end
        $sformat(path, "%0s/conv1_kernel_hex.txt", datadir); $readmemh(path, k1);
        $sformat(path, "%0s/conv1_bias_hex.txt",   datadir); $readmemh(path, b1);
        $sformat(path, "%0s/conv2_kernel_hex.txt", datadir); $readmemh(path, k2);
        $sformat(path, "%0s/conv2_bias_hex.txt",   datadir); $readmemh(path, b2);

        // reset 4 個 cycle
        rst_n = 1'b0; start = 1'b0; first = 1'b1; last = 1'b1; in_valid = 1'b0;
        din = 0; weight = 0; bias = 0; psum_in = 0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        if (only_layer == 2) begin                // 只跑 layer 2 的一組
            read_l1_bmps;
            pad_ofmap;
            layer = 2; ich_n = 64;
            run_layer(only_group, 1);
            write_bmps(only_group*OCP, OCP);
        end
        else if (only_layer == 1) begin           // 只跑 layer 1 的一組
            layer = 1; ich_n = 3;
            pad_image;
            run_layer(only_group, 1);
            write_bmps(only_group*OCP, OCP);
        end
        else begin                                // 完整：layer 1 全部，再接 layer 2 全部
            layer = 1; ich_n = 3;
            pad_image;
            run_layer(0, l1_och/OCP);
            write_bmps(0, l1_och);
            if (l1_och == 64 && l2_och > 0) begin
                pad_ofmap;                        // layer 1 的輸出直接當 layer 2 的輸入
                layer = 2; ich_n = 64;
                run_layer(0, l2_och/OCP);
                write_bmps(0, l2_och);
            end
        end

        if (tot_err == 0 && tot_chk > 0) $display("ALL PASS (%0d values checked)", tot_chk);
        else                             $display("FAIL: %0d errors", tot_err);
        $finish;
    end
endmodule
