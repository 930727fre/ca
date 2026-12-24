// PE : one input channel, KWP = 9 multipliers, registered products.
module PE #(
    parameter DW = 9,
    parameter WW = 16
)(
    input                         clk,
    input      [9*DW-1:0]         window,
    input      [9*WW-1:0]         weight,
    output reg [9*(DW+WW)-1:0]    prod
);
    localparam PW = DW + WW;

    genvar k;
    generate
        for (k = 0; k < 9; k = k + 1) begin : g_mul
            wire signed [DW-1:0] a = window[k*DW +: DW];
            wire signed [WW-1:0] b = weight[k*WW +: WW];
            wire signed [PW-1:0] p = a * b;
            always @(posedge clk) prod[k*PW +: PW] <= p;
        end
    endgenerate
endmodule
