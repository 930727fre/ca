// LineBuffer : one per input channel.
// A (2*IMG_W+3)-stage shift register. One pixel is pushed per cycle (en=1) and the
// 3x3 window is tapped out every cycle, so each pixel is read from memory only once per pass.
//
//   window layout (row-major, same order as the kernel file)
//     w0 w1 w2     <- oldest row
//     w3 w4 w5
//     w6 w7 w8     <- newest row, w8 = pixel just pushed
module LineBuffer #(
    parameter DW    = 9,
    parameter IMG_W = 226
)(
    input                clk,
    input                en,
    input  [DW-1:0]      din,
    output [9*DW-1:0]    window      // {w8, w7, ... , w1, w0}
);
    localparam DEPTH = 2*IMG_W + 3;

    // sr[DW-1:0] is the newest pixel. No reset: data is qualified by the valid chain in Ctrl.
    reg [DEPTH*DW-1:0] sr;

    always @(posedge clk)
        if (en) sr <= {sr[(DEPTH-1)*DW-1:0], din};

    genvar r, c;
    generate
        for (r = 0; r < 3; r = r + 1) begin : g_row
            for (c = 0; c < 3; c = c + 1) begin : g_col
                // age of w(r,c) in pushes : (2-r) rows and (2-c) columns ago
                assign window[(r*3+c)*DW +: DW] = sr[((2-r)*IMG_W + (2-c))*DW +: DW];
            end
        end
    endgenerate
endmodule
