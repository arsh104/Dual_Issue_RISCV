`timescale 1ns/1ps

module tb_pipelined_bp;
    reg clk = 0;
    reg reset = 1;
    always #5 clk = ~clk;

    wire [31:0] pc, ins, alu, wb;

    rv32_pipelined dut (
        .clk(clk),
        .reset(reset),
        .dbg_pc(pc),
        .dbg_instr(ins),
        .dbg_alu(alu),
        .dbg_wb_data(wb)
    );

    initial begin
        $dumpfile("waveforms.vcd");
        $dumpvars(2, tb_pipelined_bp);

        #22 reset = 0;
        #2500;
        $finish;
    end
endmodule
