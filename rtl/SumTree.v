// SumTree：N 個有號 W 位元數的平衡加法樹（純組合邏輯）。
// 遞迴地把輸入切成兩半各自相加，所以深度只有 ceil(log2(N)) 個加法器；
// 如果用 for 迴圈一個一個加，合成出來會是 N-1 個加法器串成一長條，路徑很長。
module SumTree #(
    parameter N = 9,                    // 要相加的數量
    parameter W = 31                    // 每個數的位寬（輸入已經 sign extension 過）
)(
    input  [N*W-1:0]        din,        // N 個數
    output signed [W-1:0]   sum         // 總和
);
    generate
        if (N == 1) begin : g_leaf                      // 只剩一個數：直接接出去（遞迴終點）
            assign sum = din[W-1:0];
        end
        else begin : g_split                            // 兩個以上：切成左右兩半
            localparam NL = N / 2;                      // 左半邊的數量
            localparam NR = N - NL;                     // 右半邊的數量
            wire signed [W-1:0] sl, sr;                 // 左右兩半各自的和
            SumTree #(.N(NL), .W(W)) u_l (.din(din[NL*W-1:0]),   .sum(sl));     // 遞迴：左半
            SumTree #(.N(NR), .W(W)) u_r (.din(din[N*W-1:NL*W]), .sum(sr));     // 遞迴：右半
            assign sum = sl + sr;                       // 最後一個加法器把兩半加起來
        end
    endgenerate
endmodule
