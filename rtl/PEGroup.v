// PEGroup：負責一個輸出 channel。
// 裡面有 ICP 個 PE（共 ICP*9 個乘法器），再用 AdderTree 把全部乘積加成一個數。
module PEGroup #(
    parameter ICP = 4,                  // 一次處理幾個輸入 channel
    parameter DW  = 9,                  // 像素位寬
    parameter WW  = 16,                 // weight 位寬
    parameter SW  = 31                  // 加總結果位寬
)(
    input                     clk,      // 時脈
    input  [ICP*9*DW-1:0]     window,   // ICP 個輸入 channel 的 3x3 視窗
    input  [ICP*9*WW-1:0]     weight,   // 這個輸出 channel 對應的 ICP 個 kernel
    output signed [SW-1:0]    sum       // 所有乘積的總和
);
    localparam PW = DW + WW;            // 乘積位寬
    wire [ICP*9*PW-1:0] prod;           // 全部 ICP*9 個乘積

    genvar c;
    generate
        for (c = 0; c < ICP; c = c + 1) begin : g_pe        // 每個輸入 channel 一個 PE
            PE #(.DW(DW), .WW(WW)) u_pe (
                .clk    (clk),
                .window (window[c*9*DW +: 9*DW]),           // 第 c 個 channel 的視窗
                .weight (weight[c*9*WW +: 9*WW]),           // 第 c 個 channel 的 kernel
                .prod   (prod  [c*9*PW +: 9*PW])            // 第 c 個 channel 的 9 個乘積
            );
        end
    endgenerate

    // 把 ICP*9 個乘積加起來（兩級 pipeline）
    AdderTree #(.ICP(ICP), .PW(PW), .SW(SW)) u_tree (.clk(clk), .din(prod), .sum(sum));
endmodule
