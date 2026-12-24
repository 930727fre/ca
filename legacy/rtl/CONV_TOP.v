// CONV_TOP : VGG-16 conv1_1 / conv1_2 accelerator.  ICP=4, OCP=4, KWP=9 -> 144 multipliers.
// All memories (image, weight, bias, partial sum, output) are in the testbench.
//
// One pass = push one 226x226 padded frame of 4 input channels, get 4 output channels.
//   first=1 : ignore psum_in (start from 0)
//   last =1 : add bias and apply ReLU; otherwise dout is the raw partial sum
// first / last / weight / bias must stay stable during a pass.
module CONV_TOP #(
    parameter DW    = 9,
    parameter WW    = 16,
    parameter BW    = 16,
    parameter OW    = 36,
    parameter IMG_W = 226
)(
    input                   clk,
    input                   rst_n,
    input                   start,
    input                   first,
    input                   last,
    input                   in_valid,
    input  [4*DW-1:0]       din,        // {ch3, ch2, ch1, ch0}
    input  [4*4*9*WW-1:0]   weight,     // index = (och*4 + ich)*9 + k
    input  [4*BW-1:0]       bias,
    output                  psum_rd,
    output [15:0]           psum_addr,
    input  [4*OW-1:0]       psum_in,
    output                  out_valid,
    output [15:0]           out_addr,
    output [4*OW-1:0]       dout
);
    localparam SW = DW + WW + 6;

    wire [4*9*DW-1:0] window;
    wire              psum_stage;

    Ctrl #(.IMG_W(IMG_W)) u_ctrl (
        .clk(clk), .rst_n(rst_n), .start(start), .in_valid(in_valid),
        .psum_stage(psum_stage), .psum_addr(psum_addr),
        .out_valid(out_valid), .out_addr(out_addr)
    );

    // first / last / bias are stable for a whole pass, so register them at the input.
    // This removes the input-to-output combinational path first -> psum_rd.
    reg              first_r, last_r;
    reg  [4*BW-1:0]  bias_r;
    always @(posedge clk) begin
        first_r <= first;
        last_r  <= last;
        bias_r  <= bias;
    end
    assign psum_rd = psum_stage & ~first_r;

    genvar i, o;
    generate
        for (i = 0; i < 4; i = i + 1) begin : g_lb
            LineBuffer #(.DW(DW), .IMG_W(IMG_W)) u_lb (
                .clk(clk), .en(in_valid),
                .din(din[i*DW +: DW]), .window(window[i*9*DW +: 9*DW])
            );
        end

        for (o = 0; o < 4; o = o + 1) begin : g_och
            wire signed [SW-1:0] mac;
            reg  signed [OW-1:0] psum_r, acc, out_r;
            wire signed [BW-1:0] b = bias_r[o*BW +: BW];
            wire signed [OW-1:0] biased = last_r ? acc + b : acc;
            wire signed [OW-1:0] act;

            PEGroup #(.DW(DW), .WW(WW), .SW(SW)) u_peg (
                .clk(clk), .window(window),
                .weight(weight[o*36*WW +: 36*WW]), .sum(mac)
            );
            ReLU #(.W(OW)) u_relu (.en(last_r), .din(biased), .dout(act));

            always @(posedge clk) begin
                psum_r <= first_r ? {OW{1'b0}} : psum_in[o*OW +: OW];
                acc    <= psum_r + mac;
                out_r  <= act;
            end
            assign dout[o*OW +: OW] = out_r;
        end
    endgenerate
endmodule
