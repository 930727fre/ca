// PEGroup : one output channel = 4 PEs (36 multipliers) + AdderTree.
module PEGroup #(
    parameter DW = 9,
    parameter WW = 16,
    parameter SW = 31
)(
    input                     clk,
    input  [4*9*DW-1:0]       window,   // windows of the 4 input channels
    input  [4*9*WW-1:0]       weight,   // 4 kernels of this output channel
    output signed [SW-1:0]    sum
);
    localparam PW = DW + WW;
    wire [36*PW-1:0] prod;

    genvar c;
    generate
        for (c = 0; c < 4; c = c + 1) begin : g_pe
            PE #(.DW(DW), .WW(WW)) u_pe (
                .clk    (clk),
                .window (window[c*9*DW +: 9*DW]),
                .weight (weight[c*9*WW +: 9*WW]),
                .prod   (prod  [c*9*PW +: 9*PW])
            );
        end
    endgenerate

    AdderTree #(.PW(PW), .SW(SW)) u_tree (.clk(clk), .din(prod), .sum(sum));
endmodule
