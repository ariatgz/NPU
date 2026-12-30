
`timescale 1ns/1ps

module maxpool2x2_stream #(
    parameter DATA_W = 16,
    parameter IN_W   = 26,   
    parameter IN_H   = 26    
)(
    input  wire                     clk,
    input  wire                     rst,
    input  wire signed [DATA_W-1:0] in_data,   
    input  wire                     in_valid, 

    output reg  signed [DATA_W-1:0] pool_out,  
    output reg                      pool_valid,
    output reg                      pool_last  
);

    // One-line buffer: Save previous row
    reg signed [DATA_W-1:0] linebuf [0:IN_W-1];

    reg [15:0] row_cnt;
    reg [15:0] col_cnt;

    reg signed [DATA_W-1:0] v_max_left;  // Left 2x1 vertical max
    reg signed [DATA_W-1:0] top_pix;
    reg signed [DATA_W-1:0] bottom_pix;
    reg signed [DATA_W-1:0] v_max;

    integer i;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            row_cnt    <= 16'd0;
            col_cnt    <= 16'd0;
            pool_out   <= {DATA_W{1'b0}};
            pool_valid <= 1'b0;
            pool_last  <= 1'b0;
            v_max_left <= {DATA_W{1'b0}};
            for (i = 0; i < IN_W; i = i + 1)
                linebuf[i] <= {DATA_W{1'b0}};
        end else begin
            pool_valid <= 1'b0;
            pool_last  <= 1'b0;

            if (in_valid) begin
                // Read upper value from line buffer
                top_pix    = linebuf[col_cnt];
                bottom_pix = in_data;

                if (row_cnt[0] == 1'b0) begin
                    linebuf[col_cnt] <= in_data;

                end else begin
                    if (top_pix >= bottom_pix)
                        v_max = top_pix;
                    else
                        v_max = bottom_pix;

                    if (col_cnt[0] == 1'b0) begin
                        v_max_left <= v_max;
                    end else begin
                        if (v_max >= v_max_left)
                            pool_out <= v_max;
                        else
                            pool_out <= v_max_left;

                        pool_valid <= 1'b1;

                        if ((row_cnt == IN_H-1) && (col_cnt == IN_W-1)) begin
                            pool_last <= 1'b1;
                        end
                    end
                end

                // Increment col/row counter
                if (col_cnt == IN_W-1) begin
                    col_cnt <= 16'd0;
                    if (row_cnt == IN_H-1)
                        row_cnt <= 16'd0;
                    else
                        row_cnt <= row_cnt + 16'd1;
                end else begin
                    col_cnt <= col_cnt + 16'd1;
                end
            end
        end
    end

endmodule