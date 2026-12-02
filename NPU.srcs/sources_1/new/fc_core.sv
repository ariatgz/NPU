`timescale 1ns / 1ps


module fc_core#(

    parameter int FEAT_DIM = 676,
    parameter int NUM_CLASS = 10

)(

    input logic clk,
    input logic reset,
    input logic start,


    input logic signed [7:0]  feat_vec [0:FEAT_DIM-1],

    output logic scores_valid,
    output logic signed [31:0] scores[0:NUM_CLASS-1]

    );


    localparam int W_DEPTH = NUM_CLASS * FEAT_DIM ;
    localparam int W_ADDR_W = $clog2(W_DEPTH);
    localparam int B_ADDR_W= $clog2(NUM_CLASS);


    logic signed [7:0] weight_q;
    logic signed [31:0] bias_q;


    logic [W_ADDR_W-1:0] weight_addr;
    logic [B_ADDR_W-1:0] bias_addr;

    logic [9:0] feat_idx;
    logic [3:0] class_idx;

    always_comb begin
        weight_addr = class_idx *FEAT_DIM + feat_idx;
        bias_addr = class_idx[B_ADDR_W-1:0];
    end

    fc_weight_rom # (
        .FEAT_DIM(FEAT_DIM),
        .NUM_CLASS(NUM_CLASS),
        .DATA_W(8),
        .HEX_PATH("fc_weights.hex")

    ) u_weight_rom (
        .addr(weight_addr),
        .data_out(weight_q)

    );

    fc_bias_rom # (
        .NUM_CLASS(NUM_CLASS),
        .DATA_W(32),
        .HEX_PATH("fc_bias.hex")

    ) u_bias_rom (
        .addr(bias_addr),
        .data_out(bias_q)

    );
        
    

    typedef enum logic [1:0] {  
        S_IDLE,
        S_LOAD,
        S_RUN,
        S_DONE
    } state_t;


    state_t state, nstate;

    logic signed [31:0] acc;
    logic signed [31:0] scores_r [0:NUM_CLASS-1];


    integer k;
    always_ff @(posedge clk or posedge reset  ) begin 
        if(reset) begin

            state<= S_IDLE;
            feat_idx <= '0;
            class_idx <= '0;
            acc <= '0;
            scores_valid <= 1'b0;
            for(k=0;k<NUM_CLASS;k++) begin
                
                scores_r[k] <= 32'sb0;
            end
        end else begin
            state <= nstate;

            case (state)
                S_IDLE:begin
                    scores_valid <= 1'b0;
                    if(start) begin
                        class_idx <= 4'd0;
                        feat_idx <= 10'd0;
                    end
                end
                S_LOAD: begin
                    acc <= bias_q;
                    feat_idx <= 10'd0;
                end
                S_RUN: begin
                    logic signed [31:0] feat32,w32,mul;

                    feat32 = feat_vec[feat_idx];
                    w32 = weight_q;
                    mul = feat32 * w32;

                    acc <= acc + mul;
                    if(feat_idx == FEAT_DIM-1) begin
                        scores_r[class_idx] <=acc + mul;

                        if(class_idx == NUM_CLASS-1)begin
                            scores_valid <= 1'b1;
                        end else begin
                            class_idx <= class_idx + 1'b1;
                            feat_idx <= 10'd0;
                        end
                    end else begin
                        feat_idx <=feat_idx + 1'd1;
                    end
                end
                S_DONE: begin
                end
            endcase


        end
        
    end



    always_comb begin
        nstate = state;
        case (state) 
            S_IDLE: if (start) nstate=S_LOAD;
            S_LOAD: nstate= S_RUN;
            S_RUN: begin
                if((feat_idx == FEAT_DIM-1) && (class_idx == NUM_CLASS-1))
                    nstate = S_DONE;
                else if ((feat_idx == FEAT_DIM-1) && (class_idx < NUM_CLASS - 1))
                    nstate = S_LOAD;
            end
            S_DONE: if (!start) nstate= S_IDLE;
        endcase
    end
   
        
    genvar gi;
    generate
        for(gi = 0;gi < NUM_CLASS;gi++) begin
            always_comb scores[gi] = scores_r[gi];
        end
    endgenerate



endmodule
