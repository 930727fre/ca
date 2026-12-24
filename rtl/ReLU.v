// ReLU：負數變 0，正數不變。
// en=0 時直接通過：中間 pass 輸出的是 partial sum，必須保留正負號，不能做 ReLU。
module ReLU #(
    parameter W = 36                    // 資料位寬
)(
    input                  en,          // 1：做 ReLU（最後一個 pass）；0：直接通過
    input  signed [W-1:0]  din,         // 輸入
    output signed [W-1:0]  dout         // 輸出
);
    // 最高位元 din[W-1] 是符號位元，1 代表負數
    assign dout = (en && din[W-1]) ? {W{1'b0}} : din;
endmodule
