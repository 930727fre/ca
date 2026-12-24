// AdderTree：把 ICP*9 個有號乘積加成一個數，分兩級暫存器，ICP 可以是任意值。
//   第 A 級（v[2]）：每個輸入 channel 的 9 個乘積相加 -> 一個 channel 和（共 ICP 個暫存器）
//   第 B 級（v[3]）：ICP 個 channel 和相加           -> 一個總和（1 個暫存器）
// 兩級都用平衡的加法樹（SumTree），邏輯深度是：
//   第 A 級 ceil(log2(9)) = 4 個加法器，第 B 級 ceil(log2(ICP)) 個加法器。
// latency 永遠是 2 個 cycle，所以 Ctrl 的 valid chain 不用跟著 ICP 改。
// 位寬：SW = PW + ceil(log2(ICP*9))，加再多也不會溢位。
module AdderTree #(
    parameter ICP = 4,                  // 輸入 channel 數
    parameter PW  = 25,                 // 每個乘積的位寬
    parameter SW  = 31                  // 輸出總和的位寬
)(
    input                       clk,    // 時脈
    input      [ICP*9*PW-1:0]   din,    // ICP*9 個乘積
    output reg signed [SW-1:0]  sum     // 總和（第 B 級暫存器）
);
    // ---- 先把每個乘積做 sign extension，擴展成 SW 位元 ----
    wire [ICP*9*SW-1:0] ext;
    genvar k;
    generate
        for (k = 0; k < ICP*9; k = k + 1) begin : g_ext
            // 高位補上符號位元（乘積的最高位），數值不變、位寬變大
            assign ext[k*SW +: SW] = {{(SW-PW){din[k*PW+PW-1]}}, din[k*PW +: PW]};
        end
    endgenerate

    // ---- 第 A 級：每個輸入 channel 一棵 9 輸入的加法樹 ----
    wire [ICP*SW-1:0] ch_sum;           // 組合邏輯的 channel 和
    reg  [ICP*SW-1:0] ch_sum_r;         // 打一拍之後的 channel 和
    genvar c;
    generate
        for (c = 0; c < ICP; c = c + 1) begin : g_ch
            SumTree #(.N(9), .W(SW)) u_ch (.din(ext[c*9*SW +: 9*SW]), .sum(ch_sum[c*SW +: SW]));
        end
    endgenerate
    always @(posedge clk) ch_sum_r <= ch_sum;           // pipeline 切一刀

    // ---- 第 B 級：一棵 ICP 輸入的加法樹 ----
    wire signed [SW-1:0] total;         // 組合邏輯的總和
    SumTree #(.N(ICP), .W(SW)) u_tot (.din(ch_sum_r), .sum(total));
    always @(posedge clk) sum <= total;                 // pipeline 再切一刀
endmodule
