// PE：處理一個輸入 channel 的一個 3x3 視窗。9 個乘法器，乘積存進暫存器。
// 這是 datapath pipeline 的第 1 級（Ctrl 裡的 v[1]）。
module PE #(
    parameter DW = 9,                   // 像素位寬（有號）
    parameter WW = 16                   // weight 位寬（有號）
)(
    input                         clk,      // 時脈
    input      [9*DW-1:0]         window,   // 3x3 視窗的 9 個像素
    input      [9*WW-1:0]         weight,   // 對應的 9 個 weight
    output reg [9*(DW+WW)-1:0]    prod      // 9 個乘積（已打一拍）
);
    localparam PW = DW + WW;            // 乘積位寬：兩個有號數相乘，位寬相加就不會溢位

    genvar k;
    generate
        for (k = 0; k < 9; k = k + 1) begin : g_mul     // 9 個乘法器
            wire signed [DW-1:0] a = window[k*DW +: DW];    // 取出第 k 個像素
            wire signed [WW-1:0] b = weight[k*WW +: WW];    // 取出第 k 個 weight
            wire signed [PW-1:0] p = a * b;                 // 有號乘法
            always @(posedge clk) prod[k*PW +: PW] <= p;    // 乘積存進暫存器（pipeline 切一刀）
        end
    endgenerate
endmodule
