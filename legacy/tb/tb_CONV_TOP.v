`timescale 1ns/1ps
// Testbench for CONV_TOP: runs VGG-16 conv1_1 and conv1_2 on cat224.bmp.
//   - owns every memory: padded input, weights, biases, partial sums, outputs
//   - inputs change on the negative clock edge, the DUT samples on the positive edge
//   - self-checking: compares the full 36-bit dout with a behavioral convolution
//   - counts execution cycles and memory accesses
//   - writes layer1/cat_VGG<n>.bmp and layer2/conv2_cat_VGG<n>.bmp (n = 0..63)
//
// Plusargs
//   +DATA=<dir>       folder holding cat224.bmp and the *_hex.txt files (default ../../data)
//   +L1_GROUPS=<n>    number of 4-channel output groups to run in layer 1 (default 16 = all)
//   +L2_GROUPS=<n>    same for layer 2 (default 16; skipped unless layer 1 ran completely)
//   +CHECK_STEP=<n>   check 1 of every n output values (default 61; 1 = check all, slow)
//   +STALL            insert random idle cycles on in_valid
//   +ONLY_LAYER=<1|2> +ONLY_GROUP=<0..15>   run a single output group (4 images); used to
//                     split the gate-level simulation into independent jobs
//   +L1_BMP=<dir>     with ONLY_LAYER=2: folder with the 64 layer-1 images used as input
// Macros: GATE (annotate SDF_FILE), FSDB / VCD (dump waveform)
`ifndef PERIOD
`define PERIOD 2.0
`endif
`ifndef SDF_FILE
`define SDF_FILE "CONV_TOP.sdf"
`endif

module tb_CONV_TOP;
    localparam W    = 224;
    localparam PADW = 226;
    localparam NPIX = W*W;          // 50176
    localparam NPAD = PADW*PADW;    // 51076

    // ---------------------------------------------------------------- DUT
    reg             clk, rst_n, start, first, last, in_valid;
    reg  [35:0]     din;
    reg  [2303:0]   weight;
    reg  [63:0]     bias;
    reg  [143:0]    psum_in;
    wire            psum_rd, out_valid;
    wire [15:0]     psum_addr, out_addr;
    wire [143:0]    dout;

    CONV_TOP u_dut (
        .clk(clk), .rst_n(rst_n), .start(start), .first(first), .last(last),
        .in_valid(in_valid), .din(din), .weight(weight), .bias(bias),
        .psum_rd(psum_rd), .psum_addr(psum_addr), .psum_in(psum_in),
        .out_valid(out_valid), .out_addr(out_addr), .dout(dout)
    );

    initial clk = 1'b0;
    always #(`PERIOD/2.0) clk = ~clk;

`ifdef GATE
    initial $sdf_annotate(`SDF_FILE, u_dut);
`endif
`ifdef FSDB
    initial begin
        $fsdbDumpfile("CONV_TOP.fsdb");
        $fsdbDumpvars(1, tb_CONV_TOP);
        $fsdbDumpvars(1, u_dut);
    end
`endif
`ifdef VCD
    initial begin
        $dumpfile("CONV_TOP.vcd");
        $dumpvars(1, u_dut);
    end
`endif

    // ---------------------------------------------------------------- memories
    reg        [7:0]  bmp   [0:150581];       // 54-byte header + 224*224*3
    reg signed [15:0] k1    [0:1727];
    reg signed [15:0] b1    [0:63];
    reg signed [15:0] k2    [0:36863];
    reg signed [15:0] b2    [0:63];
    reg signed [8:0]  pad   [0:64*NPAD-1];    // padded input of the running layer, {sign 0, 8 bits}
    reg        [7:0]  ofmap [0:64*NPIX-1];    // 8-bit output of the running layer
    reg        [143:0] psum [0:NPIX-1];       // partial sums of 4 output channels

    // ---------------------------------------------------------------- statistics
    integer cyc, cyc0, checked, errors;
    integer n_in, n_wgt, n_bias, n_prd, n_pwr, n_out;
    integer tot_err, tot_chk;
    always @(posedge clk) cyc = cyc + 1;

    // ---------------------------------------------------------------- run state
    integer layer, ich_n, og, ig;             // ig/og: input / output channel group
    integer l1_groups, l2_groups, check_step, stall, seed;
    integer only_layer, only_group;
    integer out_cnt;
    reg [1023:0] datadir, l1dir;

    // weight / bias of the running layer
    function signed [15:0] get_k(input integer idx);
        get_k = (layer == 1) ? k1[idx] : k2[idx];
    endfunction
    function signed [15:0] get_b(input integer idx);
        get_b = (layer == 1) ? b1[idx] : b2[idx];
    endfunction

    // behavioral reference: full 36-bit result of output channel oc at pixel address a
    function signed [35:0] ref_conv(input integer oc, input integer a);
        integer c, i, j, y, x;
        reg signed [35:0] s, p, q;
        begin
            y = a / W;
            x = a % W;
            s = get_b(oc);
            for (c = 0; c < ich_n; c = c + 1)
                for (i = 0; i < 3; i = i + 1)
                    for (j = 0; j < 3; j = j + 1) begin
                        p = pad[c*NPAD + (y+i)*PADW + (x+j)];
                        q = get_k((oc*ich_n + c)*9 + i*3 + j);
                        s = s + p*q;
                    end
            ref_conv = (s < 0) ? 36'sd0 : s;
        end
    endfunction

    // ---------------------------------------------------------------- partial-sum read port
    always @(negedge clk)
        if (psum_rd === 1'b1) begin
            psum_in = psum[psum_addr];
            n_prd   = n_prd + 4;
        end

    // ---------------------------------------------------------------- output port
    integer o, oc;
    reg signed [35:0] val, exp;
    always @(negedge clk)
        if (out_valid === 1'b1) begin
            if (out_addr !== out_cnt[15:0]) begin
                errors = errors + 1;
                if (errors <= 10) $display("ERROR: out_addr=%0d, expected %0d", out_addr, out_cnt);
            end
            if (!last) begin
                psum[out_addr] = dout;
                n_pwr = n_pwr + 4;
            end
            else begin
                for (o = 0; o < 4; o = o + 1) begin
                    val = dout[o*36 +: 36];
                    oc  = og*4 + o;
                    // ULP: layer 1 takes [11:4], layer 2 takes [14:7]
                    ofmap[oc*NPIX + out_addr] = (layer == 1) ? val[11:4] : val[14:7];
                    if ((out_cnt*4 + o) % check_step == 0) begin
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
                n_out = n_out + 4;
            end
            out_cnt = out_cnt + 1;
        end

    // ---------------------------------------------------------------- one pass
    integer c, k, n, t;
    task run_pass;
        begin
            // weights / biases / flags, stable for the whole pass
            @(negedge clk);
            weight = 2304'd0;
            for (t = 0; t < 4; t = t + 1)
                for (c = 0; c < 4; c = c + 1)
                    if (ig*4 + c < ich_n)
                        for (k = 0; k < 9; k = k + 1) begin
                            weight[((t*4 + c)*9 + k)*16 +: 16] =
                                get_k(((og*4 + t)*ich_n + ig*4 + c)*9 + k);
                            n_wgt = n_wgt + 1;
                        end
            first = (ig == 0);
            last  = ((ig + 1)*4 >= ich_n);
            if (last)
                for (t = 0; t < 4; t = t + 1) begin
                    bias[t*16 +: 16] = get_b(og*4 + t);
                    n_bias = n_bias + 1;
                end
            out_cnt = 0;
            start   = 1'b1;
            @(negedge clk);
            start   = 1'b0;
            // stream the padded frame, one pixel of up to 4 channels per cycle
            n = 0;
            while (n < NPAD) begin
                if (stall != 0 && ($random(seed) & 3) == 0) begin
                    in_valid = 1'b0;
                    din      = 36'hx;
                end
                else begin
                    in_valid = 1'b1;
                    din      = 36'd0;
                    for (c = 0; c < 4; c = c + 1)
                        if (ig*4 + c < ich_n) begin
                            din[c*9 +: 9] = pad[(ig*4 + c)*NPAD + n];
                            n_in = n_in + 1;
                        end
                    n = n + 1;
                end
                @(negedge clk);
            end
            in_valid = 1'b0;
            // out_cnt changes on negedge; poll on posedge so the cycle count has no race
            while (out_cnt < NPIX) @(posedge clk);
            #0.1;
        end
    endtask

    task run_layer(input integer g_first, input integer groups);
        begin
            n_in = 0; n_wgt = 0; n_bias = 0; n_prd = 0; n_pwr = 0; n_out = 0;
            checked = 0; errors = 0;
            cyc0 = cyc;
            for (og = g_first; og < g_first + groups; og = og + 1) begin
                for (ig = 0; ig*4 < ich_n; ig = ig + 1) begin
                    run_pass;
                    if (only_layer != 0) begin
                        $display("layer%0d group %0d: pass %0d done", layer, og, ig);
                        $fflush;
                    end
                end
                $display("layer%0d: output group %0d/%0d done, cycle %0d, errors %0d",
                         layer, og-g_first+1, groups, cyc - cyc0, errors);
            end
            $display("---------------- layer %0d (%0d of 64 output channels) ----------------", layer, groups*4);
            $display("cycles               : %0d", cyc - cyc0);
            $display("input  pixel reads   : %0d", n_in);
            $display("weight reads         : %0d", n_wgt);
            $display("bias   reads         : %0d", n_bias);
            $display("partial-sum reads    : %0d", n_prd);
            $display("partial-sum writes   : %0d", n_pwr);
            $display("final output writes  : %0d", n_out);
            $display("total memory accesses: %0d", n_in + n_wgt + n_bias + n_prd + n_pwr + n_out);
            $display("checked / errors     : %0d / %0d", checked, errors);
            tot_err = tot_err + errors;
            tot_chk = tot_chk + checked;
        end
    endtask

    // ---------------------------------------------------------------- padding
    integer h, w, ch;
    task pad_image;      // BMP is stored bottom-up in B,G,R order; channel 0 = B
        for (ch = 0; ch < 3; ch = ch + 1)
            for (h = 0; h < PADW; h = h + 1)
                for (w = 0; w < PADW; w = w + 1)
                    if (h == 0 || h == PADW-1 || w == 0 || w == PADW-1)
                        pad[ch*NPAD + h*PADW + w] = 9'd0;
                    else
                        pad[ch*NPAD + h*PADW + w] = {1'b0, bmp[54 + ((W-h)*W + (w-1))*3 + ch]};
    endtask

    task pad_ofmap;      // layer-1 output -> layer-2 input
        for (ch = 0; ch < 64; ch = ch + 1)
            for (h = 0; h < PADW; h = h + 1)
                for (w = 0; w < PADW; w = w + 1)
                    if (h == 0 || h == PADW-1 || w == 0 || w == PADW-1)
                        pad[ch*NPAD + h*PADW + w] = 9'd0;
                    else
                        pad[ch*NPAD + h*PADW + w] = {1'b0, ofmap[ch*NPIX + (h-1)*W + (w-1)]};
    endtask

    // ---------------------------------------------------------------- BMP output (24-bit gray)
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
            for (q = 0; q < 54; q = q + 1) $fwrite(fd, "%c", bmp[q]);
            for (r = W-1; r >= 0; r = r - 1)
                for (q = 0; q < W; q = q + 1) begin
                    px = ofmap[m*NPIX + r*W + q];
                    $fwrite(fd, "%c%c%c", px, px, px);
                end
            $fclose(fd);
        end
    endtask

    // ---------------------------------------------------------------- load layer-1 images back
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

    // ---------------------------------------------------------------- main
    initial begin
        if (!$value$plusargs("DATA=%s", datadir))         datadir    = "../../data";
        if (!$value$plusargs("L1_GROUPS=%d", l1_groups))  l1_groups  = 16;
        if (!$value$plusargs("L2_GROUPS=%d", l2_groups))  l2_groups  = 16;
        if (!$value$plusargs("CHECK_STEP=%d", check_step)) check_step = 61;
        if (!$value$plusargs("ONLY_LAYER=%d", only_layer)) only_layer = 0;
        if (!$value$plusargs("ONLY_GROUP=%d", only_group)) only_group = 0;
        if (!$value$plusargs("L1_BMP=%s", l1dir))          l1dir      = "layer1";
        stall = $test$plusargs("STALL") ? 1 : 0;
        seed  = 1;
        cyc = 0; tot_err = 0; tot_chk = 0; out_cnt = 0;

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

        rst_n = 1'b0; start = 1'b0; first = 1'b1; last = 1'b1; in_valid = 1'b0;
        din = 36'd0; weight = 2304'd0; bias = 64'd0; psum_in = 144'd0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        if (only_layer == 2) begin
            read_l1_bmps;
            pad_ofmap;
            layer = 2; ich_n = 64;
            run_layer(only_group, 1);
            write_bmps(only_group*4, 4);
        end
        else if (only_layer == 1) begin
            layer = 1; ich_n = 3;
            pad_image;
            run_layer(only_group, 1);
            write_bmps(only_group*4, 4);
        end
        else begin
            layer = 1; ich_n = 3;
            pad_image;
            run_layer(0, l1_groups);
            write_bmps(0, l1_groups*4);
            if (l1_groups == 16 && l2_groups > 0) begin
                pad_ofmap;
                layer = 2; ich_n = 64;
                run_layer(0, l2_groups);
                write_bmps(0, l2_groups*4);
            end
        end

        if (tot_err == 0 && tot_chk > 0) $display("ALL PASS (%0d values checked)", tot_chk);
        else                             $display("FAIL: %0d errors", tot_err);
        $finish;
    end
endmodule
