// CONV_TOP：VGG-16 conv1_1 / conv1_2 卷積加速器，平行度可以調整。
//   ICP = 每個 pass 處理幾個輸入 channel（每個 channel 一個 LineBuffer + 一個 PE）
//   OCP = 每個 pass 產生幾個輸出 channel（每個 channel 一個 PEGroup）
//   乘法器數量 = ICP * OCP * 9。原本 HW5 的設計是 ICP = OCP = 4（144 個乘法器）。
// 所有記憶體（影像、weight、bias、partial sum、輸出）都放在 testbench，這裡只有運算。
//
// 一個 pass = 推入一張 226x226 補零影像的 ICP 個輸入 channel，得到 OCP 個輸出 channel。
//   first=1：第一個 pass，忽略 psum_in（從 0 開始累加）
//   last =1：最後一個 pass，加上 bias 並做 ReLU；否則 dout 輸出的是原始 partial sum
// first / last / weight / bias 在整個 pass 期間都不會變。
//
// datapath pipeline（填滿之後每個 cycle 輸出一個像素；valid chain 見 Ctrl）
//   v0 視窗 | v1 乘法 | v2 channel 和 | v3 加總 | v4 累加 | v5 ReLU / 輸出
module CONV_TOP #(
    parameter ICP   = 4,                // 輸入 channel 平行度
    parameter OCP   = 4,                // 輸出 channel 平行度
    parameter DW    = 9,                // 像素位寬
    parameter WW    = 16,               // weight 位寬
    parameter BW    = 16,               // bias 位寬
    parameter OW    = 36,               // 輸出 / partial sum 位寬
    parameter IMG_W = 226               // 補零後的影像寬度
)(
    input                       clk,        // 時脈
    input                       rst_n,      // 非同步 reset，低電位有效
    input                       start,      // 每個 pass 開始前的 1 個 cycle 脈衝
    input                       first,      // 這是第一個 pass
    input                       last,       // 這是最後一個 pass
    input                       in_valid,   // din 這個 cycle 有效
    input  [ICP*DW-1:0]         din,        // ICP 個 channel 的像素 {ch ICP-1, ..., ch1, ch0}
    input  [OCP*ICP*9*WW-1:0]   weight,     // 全部 weight，索引 = (輸出ch*ICP + 輸入ch)*9 + k
    input  [OCP*BW-1:0]         bias,       // OCP 個 bias
    output                      psum_rd,    // 要求 testbench 提供 partial sum
    output [15:0]               psum_addr,  // partial sum 位址
    input  [OCP*OW-1:0]         psum_in,    // testbench 送進來的 partial sum
    output                      out_valid,  // dout 有效
    output [15:0]               out_addr,   // dout 位址
    output [OCP*OW-1:0]         dout        // OCP 個輸出
);
    localparam SW = DW + WW + $clog2(ICP*9);    // 加總位寬：乘積位寬 + 相加個數所需的位元

    wire [ICP*9*DW-1:0] window;         // ICP 個 3x3 視窗
    wire                psum_stage;     // Ctrl 說：這拍要讀 partial sum

    // ---- 控制器：計數、valid chain、位址 ----
    Ctrl #(.IMG_W(IMG_W)) u_ctrl (
        .clk(clk), .rst_n(rst_n), .start(start), .in_valid(in_valid),
        .psum_stage(psum_stage), .psum_addr(psum_addr),
        .out_valid(out_valid), .out_addr(out_addr)
    );

    // first / last / bias 整個 pass 都不變，所以在輸入端先打一拍。
    // 這樣可以切斷「輸入直接經過組合邏輯到輸出」的路徑（testbench 在負緣給值，這種路徑沒有時間）。
    reg               first_r, last_r;
    reg  [OCP*BW-1:0] bias_r;
    always @(posedge clk) begin
        first_r <= first;
        last_r  <= last;
        bias_r  <= bias;
    end
    assign psum_rd = psum_stage & ~first_r;     // 第一個 pass 不需要讀 partial sum

    genvar i, o;
    generate
        // ---- 每個輸入 channel 一個 LineBuffer ----
        for (i = 0; i < ICP; i = i + 1) begin : g_lb
            LineBuffer #(.DW(DW), .IMG_W(IMG_W)) u_lb (
                .clk(clk), .en(in_valid),
                .din(din[i*DW +: DW]), .window(window[i*9*DW +: 9*DW])
            );
        end

        // ---- 每個輸出 channel 一組：PEGroup + 累加 + bias + ReLU ----
        for (o = 0; o < OCP; o = o + 1) begin : g_och
            wire signed [SW-1:0] mac;               // 這個 pass 的乘加結果
            reg  signed [OW-1:0] psum_r, acc, out_r;// partial sum、累加結果、輸出暫存器
            wire signed [BW-1:0] b = bias_r[o*BW +: BW];                         // 這個 channel 的 bias
            wire signed [OW-1:0] biased = last_r ? acc + {{(OW-BW){b[BW-1]}}, b} : acc;  // 最後一個 pass 才加 bias
            wire signed [OW-1:0] act;               // ReLU 之後

            // 所有輸入 channel 的視窗共用；weight 取這個輸出 channel 的那一段
            PEGroup #(.ICP(ICP), .DW(DW), .WW(WW), .SW(SW)) u_peg (
                .clk(clk), .window(window),
                .weight(weight[o*ICP*9*WW +: ICP*9*WW]), .sum(mac)
            );
            ReLU #(.W(OW)) u_relu (.en(last_r), .din(biased), .dout(act));

            always @(posedge clk) begin
                psum_r <= first_r ? {OW{1'b0}} : psum_in[o*OW +: OW];   // 第 3 級：取 partial sum（第一個 pass 用 0）
                acc    <= psum_r + {{(OW-SW){mac[SW-1]}}, mac};          // 第 4 級：累加
                out_r  <= act;                                           // 第 5 級：輸出
            end
            assign dout[o*OW +: OW] = out_r;
        end
    endgenerate
endmodule
