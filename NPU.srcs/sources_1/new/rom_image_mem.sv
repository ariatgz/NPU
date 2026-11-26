`timescale 1ns / 1ps



module rom_image_mem #(
    parameter IMAGE_SIZE = 784
)(
    input logic clk,
    input logic rd_en,
    input logic [13:0] addr,
    output logic [7:0] data_out

    );

    logic [7:0] rom_mem [0:IMAGE_SIZE-1];


    initial begin
        $display("LOADING ROM DATA INTO DISK...");
        $readmemh("input_img.hex",rom_mem);
        $display("ROM DATA LOADED INTO THE DISK.");
    end


    logic [7:0] dout_reg;


    always_ff @(posedge clk ) begin
        if(rd_en && addr < IMAGE_SIZE) begin
            dout_reg <= rom_mem[addr];
        end else begin
            dout_reg <= 8'h00;
        end
    
        
    end

assign data_out = dout_reg;

endmodule
