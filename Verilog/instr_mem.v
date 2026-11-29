module instr_mem #(
    parameter N = 100
)(
    input  wire        clk,
    input  wire        reset,
    input  wire [31:0] pc,
    input  wire        rd_wr,
    input  wire [31:0] write_data,
    output wire [31:0] read,
    output wire [31:0] read1
);
    wire [31:0] word_idx = pc >> 2;

    function [31:0] rom_word(input [31:0] idx);
        case (idx)
            32'd0:   rom_word = 32'h00500093; // addi x1, x0, 5
            32'd1:   rom_word = 32'h00A00113; // addi x2, x0, 10
            32'd2:   rom_word = 32'h002081B3; // add  x3, x1, x2   (x3 = 15)
            32'd3:   rom_word = 32'h00302023; // sw   x3, 0(x0)    (MEM[0] = 15)
            32'd4:   rom_word = 32'h00002203; // lw   x4, 0(x0)    (x4 = 15)
            32'd5:   rom_word = 32'h00108093; // addi x1, x1, 1    (loop body)
            32'd6:   rom_word = 32'h00120213; // addi x4, x4, 1
            32'd7:   rom_word = 32'hFE209CE3; // bne  x1, x2, -8   (loop back to word 5)
            32'd8:   rom_word = 32'h004182B3; // add  x5, x3, x4   (x5 = 35)
            default: rom_word = 32'h00000013; // nop
        endcase
    endfunction

    assign read  = rom_word(word_idx);
    assign read1 = rom_word(word_idx + 32'd1);
endmodule
