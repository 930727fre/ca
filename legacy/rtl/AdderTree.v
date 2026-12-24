// AdderTree : sums 36 signed products (ICP=4 x KWP=9).
// 36 -> 18 -> 9 -> 5 | register | 5 -> 3 -> 2 -> 1 | register
// Output width = PW + ceil(log2(36)) = 25 + 6 = 31 bits, so it can never overflow.
module AdderTree #(
    parameter PW = 25,
    parameter SW = 31
)(
    input                       clk,
    input      [36*PW-1:0]      din,
    output reg signed [SW-1:0]  sum
);
    wire signed [SW-1:0] l0 [0:35];
    wire signed [SW-1:0] l1 [0:17];
    wire signed [SW-1:0] l2 [0:8];
    wire signed [SW-1:0] l3 [0:4];
    reg  signed [SW-1:0] r3 [0:4];
    wire signed [SW-1:0] l4 [0:2];
    wire signed [SW-1:0] l5 [0:1];

    genvar i;
    generate
        for (i = 0; i < 36; i = i + 1) begin : g_l0   // sign extension
            assign l0[i] = {{(SW-PW){din[i*PW+PW-1]}}, din[i*PW +: PW]};
        end
        for (i = 0; i < 18; i = i + 1) begin : g_l1
            assign l1[i] = l0[2*i] + l0[2*i+1];
        end
        for (i = 0; i < 9; i = i + 1) begin : g_l2
            assign l2[i] = l1[2*i] + l1[2*i+1];
        end
        for (i = 0; i < 4; i = i + 1) begin : g_l3
            assign l3[i] = l2[2*i] + l2[2*i+1];
        end
        for (i = 0; i < 5; i = i + 1) begin : g_r3
            always @(posedge clk) r3[i] <= l3[i];
        end
    endgenerate
    assign l3[4] = l2[8];

    assign l4[0] = r3[0] + r3[1];
    assign l4[1] = r3[2] + r3[3];
    assign l4[2] = r3[4];
    assign l5[0] = l4[0] + l4[1];
    assign l5[1] = l4[2];

    always @(posedge clk) sum <= l5[0] + l5[1];
endmodule
