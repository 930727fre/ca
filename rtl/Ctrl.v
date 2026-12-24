// Ctrl：控制器。數目前推到第幾列第幾行、判斷 3x3 視窗是否有效，
//       並用一串 valid 位元（valid chain）標記 pipeline 每一級的資料是否有效。
// 視窗只有在 row>=2 且 col>=2 時才完整；每列開頭兩格的視窗會跨到上一列尾巴，所以不算。
module Ctrl #(
    parameter IMG_W = 226               // 補零後的影像寬度（224 + 左右各 1）
)(
    input             clk,              // 時脈
    input             rst_n,            // 非同步 reset，低電位有效
    input             start,            // 每個 pass 開始前的 1 個 cycle 脈衝：計數器歸零
    input             in_valid,         // 這個 cycle 有推入一個像素
    output            psum_stage,       // 這個 cycle 需要 testbench 把 partial sum 放到 psum_in
    output reg [15:0] psum_addr,        // 要讀的 partial sum 位址（第幾個輸出像素）
    output            out_valid,        // dout 這個 cycle 有效
    output reg [15:0] out_addr          // dout 對應的輸出像素位址
);
    reg [7:0] row, col;                 // 目前推入像素所在的列、行（0 ~ 225）
    reg [5:0] v;                        // valid chain，一級一個 bit：
                                        //   v[0] 視窗  v[1] 乘法  v[2] channel 和
                                        //   v[3] 加總  v[4] 累加  v[5] 輸出暫存器

    // ---- 列 / 行計數器：每推入一個像素，行 +1；行數到底就換下一列 ----
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin               // reset：歸零
            row <= 8'd0;
            col <= 8'd0;
        end
        else if (start) begin           // 新的 pass 開始：歸零
            row <= 8'd0;
            col <= 8'd0;
        end
        else if (in_valid) begin        // 只有真的推入像素時才前進（支援中途停頓）
            if (col == IMG_W-1) begin   // 到了這一列最後一格
                col <= 8'd0;            //   行歸零
                row <= row + 8'd1;      //   換下一列
            end
            else col <= col + 8'd1;     // 否則只有行 +1
        end
    end

    // ---- valid chain：每個 cycle 整串往左移一格，最右邊塞入「這拍的視窗是否有效」----
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) v <= 6'd0;          // reset：全部無效
        else        v <= {v[4:0], (in_valid && row >= 8'd2 && col >= 8'd2)};
    end

    assign psum_stage = v[2];           // 第 2 級時讀 partial sum，下一拍剛好和加總結果對齊
    assign out_valid  = v[5];           // 第 5 級就是輸出

    // ---- 位址計數器：每讀一次 partial sum / 每輸出一個像素就 +1 ----
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin               // reset：歸零
            psum_addr <= 16'd0;
            out_addr  <= 16'd0;
        end
        else if (start) begin           // 新的 pass：歸零
            psum_addr <= 16'd0;
            out_addr  <= 16'd0;
        end
        else begin
            if (psum_stage) psum_addr <= psum_addr + 16'd1;   // 讀完一筆，換下一筆
            if (out_valid)  out_addr  <= out_addr  + 16'd1;   // 輸出一筆，換下一筆
        end
    end
endmodule
