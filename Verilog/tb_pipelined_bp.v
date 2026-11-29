`timescale 1ns/1ps
`include "rv32_pipelined.v"

module tb_pipelined_bp;
    reg clk   = 0;
    reg reset = 1;
    always #5 clk = ~clk;

    wire [31:0] pc_s0, ins_s0, alu_s0, wb_s0;
    wire [31:0] pc_d0, ins_d0, alu_d0, wb_d0;
    wire [31:0] pc_d1, ins_d1, alu_d1, wb_d1;
    wire [31:0] pc_d2, ins_d2, alu_d2, wb_d2;
    wire [31:0] pc_d3, ins_d3, alu_d3, wb_d3;

    // Single-issue baseline (ISSUE_WIDTH=1, PRED_MODE=0)
    rv32_pipelined #(.PRED_MODE(0), .ISSUE_WIDTH(1)) dut_s0 (
        .clk(clk), .reset(reset), .dbg_pc(pc_s0), .dbg_instr(ins_s0), .dbg_alu(alu_s0), .dbg_wb_data(wb_s0)
    );

    // Dual-issue across all 4 PRED_MODE values (ISSUE_WIDTH=2)
    rv32_pipelined #(.PRED_MODE(0), .ISSUE_WIDTH(2)) dut_d0 (
        .clk(clk), .reset(reset), .dbg_pc(pc_d0), .dbg_instr(ins_d0), .dbg_alu(alu_d0), .dbg_wb_data(wb_d0)
    );
    rv32_pipelined #(.PRED_MODE(1), .ISSUE_WIDTH(2)) dut_d1 (
        .clk(clk), .reset(reset), .dbg_pc(pc_d1), .dbg_instr(ins_d1), .dbg_alu(alu_d1), .dbg_wb_data(wb_d1)
    );
    rv32_pipelined #(.PRED_MODE(2), .ISSUE_WIDTH(2)) dut_d2 (
        .clk(clk), .reset(reset), .dbg_pc(pc_d2), .dbg_instr(ins_d2), .dbg_alu(alu_d2), .dbg_wb_data(wb_d2)
    );
    rv32_pipelined #(.PRED_MODE(3), .ISSUE_WIDTH(2)) dut_d3 (
        .clk(clk), .reset(reset), .dbg_pc(pc_d3), .dbg_instr(ins_d3), .dbg_alu(alu_d3), .dbg_wb_data(wb_d3)
    );

    function [31:0] enc_addi(input [4:0] rd, input [4:0] rs1, input integer imm);
        enc_addi = {imm[11:0], rs1, 3'b000, rd, 7'b0010011};
    endfunction

    function [31:0] enc_bne(input [4:0] rs1, input [4:0] rs2, input integer imm);
        enc_bne = {imm[12], imm[10:5], rs2, rs1, 3'b001, imm[4:1], imm[11], 7'b1100011};
    endfunction

    function [31:0] enc_jal(input [4:0] rd, input integer imm);
        enc_jal = {imm[20], imm[10:1], imm[11], imm[19:12], rd, 7'b1101111};
    endfunction

    function [31:0] enc_jalr(input [4:0] rd, input [4:0] rs1, input integer imm);
        enc_jalr = {imm[11:0], rs1, 3'b000, rd, 7'b1100111};
    endfunction

    reg [31:0] prog [0:99];
    integer i;

    initial begin
        $dumpfile("waveforms.vcd");
        $dumpvars(0, tb_pipelined_bp);
        for (i = 0; i < 100; i = i + 1)
            prog[i] = 32'h0000_0013; // NOP

        prog[0]  = enc_addi(5'd2, 5'd0, 0);    // PC=0:  x2 = 0
        prog[1]  = enc_addi(5'd3, 5'd0, 8);    // PC=4:  x3 = 8
        prog[2]  = enc_addi(5'd4, 5'd0, 0);    // PC=8:  x4 = 0
        prog[3]  = enc_jal (5'd1, 28);         // PC=12: CALL func (40)
        prog[4]  = enc_jal (5'd1, 24);         // PC=16: CALL func (40)
        prog[5]  = enc_addi(5'd2, 5'd2, 1);    // PC=20: x2 = x2 + 1
        prog[6]  = enc_bne (5'd2, 5'd3, -12);  // PC=24: bne x2, x3, -12 (12)
        prog[7]  = enc_jal (5'd0, 0);          // PC=28: done (spin)

        prog[10] = enc_addi(5'd4, 5'd4, 5);    // PC=40: x4 = x4 + 5
        prog[11] = enc_jalr(5'd0, 5'd1, 0);    // PC=44: RET

        for (i = 0; i < 100; i = i + 1) begin
            dut_s0.u_imem.memory_array[i] = prog[i];
            dut_d0.u_imem.memory_array[i] = prog[i];
            dut_d1.u_imem.memory_array[i] = prog[i];
            dut_d2.u_imem.memory_array[i] = prog[i];
            dut_d3.u_imem.memory_array[i] = prog[i];
        end

        #22 reset = 0;
        #3000;

        $display("------------------------------------------------------------------");
        $display("Expected: x2 = 8, x4 = 80");
        $display("SINGLE ISSUE, MODE 0 : x2=%0d x4=%0d | ctrls=%0d mispreds=%0d",
                 dut_s0.u_rf.registers[2], dut_s0.u_rf.registers[4], dut_s0.perf_ctrl_cnt, dut_s0.perf_mispred_cnt);
        $display("DUAL   ISSUE, MODE 0 : x2=%0d x4=%0d | ctrls=%0d mispreds=%0d",
                 dut_d0.u_rf.registers[2], dut_d0.u_rf.registers[4], dut_d0.perf_ctrl_cnt, dut_d0.perf_mispred_cnt);
        $display("DUAL   ISSUE, MODE 1 : x2=%0d x4=%0d | ctrls=%0d mispreds=%0d",
                 dut_d1.u_rf.registers[2], dut_d1.u_rf.registers[4], dut_d1.perf_ctrl_cnt, dut_d1.perf_mispred_cnt);
        $display("DUAL   ISSUE, MODE 2 : x2=%0d x4=%0d | ctrls=%0d mispreds=%0d",
                 dut_d2.u_rf.registers[2], dut_d2.u_rf.registers[4], dut_d2.perf_ctrl_cnt, dut_d2.perf_mispred_cnt);
        $display("DUAL   ISSUE, MODE 3 : x2=%0d x4=%0d | ctrls=%0d mispreds=%0d",
                 dut_d3.u_rf.registers[2], dut_d3.u_rf.registers[4], dut_d3.perf_ctrl_cnt, dut_d3.perf_mispred_cnt);
        $display("------------------------------------------------------------------");

        if ((dut_s0.u_rf.registers[4] === 32'd80) &&
            (dut_d0.u_rf.registers[4] === 32'd80) &&
            (dut_d1.u_rf.registers[4] === 32'd80) &&
            (dut_d2.u_rf.registers[4] === 32'd80) &&
            (dut_d3.u_rf.registers[4] === 32'd80))
            $display("PASS: Single-issue and all 4 dual-issue PRED_MODE runs match.");
        else
            $display("FAIL: Register mismatch detected.");

        $finish;
    end
endmodule
