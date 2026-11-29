module decoder(
    input  wire [31:0] instr,
    output wire [6:0]  opcode,
    output reg         branch,
    output reg         jal,
    output reg         jalr,
    output reg         load,
    output reg         store,
    output wire [4:0]  rs1,
    output wire [4:0]  rs2,
    output wire [4:0]  rd,
    output reg         wr,
    output wire [2:0]  func3,
    output wire [6:0]  func7,
    output reg  [31:0] imm,
    output reg         is_imm
);
    assign opcode = instr[6:0];
    assign rd     = instr[11:7];
    assign rs1    = instr[19:15];
    assign rs2    = instr[24:20];
    assign func3  = instr[14:12];
    assign func7  = instr[31:25];

    always @(*) begin
        branch = 1'b0;
        jal    = 1'b0;
        jalr   = 1'b0;
        load   = 1'b0;
        store  = 1'b0;
        wr     = 1'b0;
        is_imm = 1'b0;
        imm    = 32'b0;

        case (opcode)
            7'b0110011: begin // R-type
                wr = 1'b1;
            end
            7'b0010011: begin // I-type ALU
                imm    = {{20{instr[31]}}, instr[31:20]};
                is_imm = 1'b1;
                wr     = 1'b1;
            end
            7'b0000011: begin // Load (LB/LH/LW/LBU/LHU)
                load   = 1'b1;
                imm    = {{20{instr[31]}}, instr[31:20]};
                is_imm = 1'b1;
                wr     = 1'b1;
            end
            7'b0100011: begin // Store (SB/SH/SW)
                store  = 1'b1;
                imm    = {{20{instr[31]}}, instr[31:25], instr[11:7]};
                is_imm = 1'b1;
            end
            7'b1100011: begin // Branch
                branch = 1'b1;
                imm    = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
            end
            7'b1101111: begin // JAL
                jal = 1'b1;
                wr  = 1'b1;
                imm = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};
            end
            7'b1100111: begin // JALR
                jalr   = 1'b1;
                wr     = 1'b1;
                is_imm = 1'b1; // ALU computes rs1 + imm
                imm    = {{20{instr[31]}}, instr[31:20]};
            end
            default: begin
                imm = 32'b0;
            end
        endcase
    end
endmodule
