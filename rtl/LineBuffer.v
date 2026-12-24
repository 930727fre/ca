// LineBuffer：每個輸入 channel 一個。
// 一條長度 (2*IMG_W + 3) 的 shift register：每個 cycle 推入一個像素，3x3 視窗直接從固定位置接線拿出來。
// 所以每個像素在一個 pass 裡只需要從記憶體讀一次，卻會被 9 個相鄰視窗用到（data reuse）。
//
//   視窗排列（和 kernel 檔案的順序相同，row-major）
//     w0 w1 w2     <- 最舊的一列
//     w3 w4 w5
//     w6 w7 w8     <- 最新的一列，w8 = 剛推入的像素
module LineBuffer #(
    parameter DW    = 9,                // 像素位寬（8-bit 無號數，前面補 1 個 0 變成有號）
    parameter IMG_W = 226               // 補零後的影像寬度
)(
    input                clk,           // 時脈
    input                en,            // 這個 cycle 有推入像素
    input  [DW-1:0]      din,           // 推入的像素
    output [9*DW-1:0]    window         // 3x3 視窗 {w8, w7, ..., w1, w0}
);
    localparam DEPTH = 2*IMG_W + 3;     // 要記住兩整列 + 3 格，才能同時看到三列

    // sr 最低的 DW 個 bit 是最新的像素。不需要 reset：資料是否有效由 Ctrl 的 valid chain 決定。
    reg [DEPTH*DW-1:0] sr;

    always @(posedge clk)
        if (en) sr <= {sr[(DEPTH-1)*DW-1:0], din};      // 整條往高位移一格，新像素放在最低位

    genvar r, c;
    generate
        for (r = 0; r < 3; r = r + 1) begin : g_row             // 視窗的第 r 列
            for (c = 0; c < 3; c = c + 1) begin : g_col         // 視窗的第 c 行
                // w(r,c) 是 (2-r) 列又 (2-c) 個像素之前推入的，所以在 sr 的這個位置
                assign window[(r*3+c)*DW +: DW] = sr[((2-r)*IMG_W + (2-c))*DW +: DW];
            end
        end
    endgenerate
endmodule
