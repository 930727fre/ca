// ReLU : negative -> 0. en=0 bypasses it (partial sums must keep their sign).
module ReLU #(
    parameter W = 36
)(
    input                  en,
    input  signed [W-1:0]  din,
    output signed [W-1:0]  dout
);
    assign dout = (en && din[W-1]) ? {W{1'b0}} : din;
endmodule
