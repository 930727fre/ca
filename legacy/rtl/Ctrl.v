// Ctrl : row/col counters, window-valid generation and the valid pipeline.
// The window is valid only when row>=2 and col>=2; the first two columns of each row
// (window wrapping around the image edge, green box in Fig. 4) are skipped.
module Ctrl #(
    parameter IMG_W = 226
)(
    input             clk,
    input             rst_n,
    input             start,        // 1-cycle pulse before every pass
    input             in_valid,
    output            psum_stage,   // partial sum must be on psum_in in this cycle
    output reg [15:0] psum_addr,
    output            out_valid,
    output reg [15:0] out_addr
);
    reg [7:0] row, col;
    reg [5:0] v;    // v[0]: window, v[1]: product, v[2]: tree mid, v[3]: tree sum,
                    // v[4]: accumulate, v[5]: output register

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row <= 8'd0;
            col <= 8'd0;
        end
        else if (start) begin
            row <= 8'd0;
            col <= 8'd0;
        end
        else if (in_valid) begin
            if (col == IMG_W-1) begin
                col <= 8'd0;
                row <= row + 8'd1;
            end
            else col <= col + 8'd1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) v <= 6'd0;
        else        v <= {v[4:0], (in_valid && row >= 8'd2 && col >= 8'd2)};
    end

    assign psum_stage = v[2];
    assign out_valid  = v[5];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            psum_addr <= 16'd0;
            out_addr  <= 16'd0;
        end
        else if (start) begin
            psum_addr <= 16'd0;
            out_addr  <= 16'd0;
        end
        else begin
            if (psum_stage) psum_addr <= psum_addr + 16'd1;
            if (out_valid)  out_addr  <= out_addr  + 16'd1;
        end
    end
endmodule
