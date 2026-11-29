`include "alu_decoder.v"
`include "alu.v"
`include "decoder.v"
`include "data_mem.v"
`include "instr_mem.v"
`include "reg_file.v"
`include "pc_addr.v"
`include "branch_predictor.v"
`include "branch_checker.v"

module rv32_pipelined #(
    parameter PRED_MODE   = 3, // 0=none, 1=bimodal, 2=gshare, 3=gshare+RAS
    parameter ISSUE_WIDTH = 2  // 1=single-issue, 2=dual-issue
)(
    input  wire        clk,
    input  wire        reset,

    output wire [31:0] dbg_pc,
    output wire [31:0] dbg_instr,
    output wire [31:0] dbg_alu,
    output wire [31:0] dbg_wb_data
);
    localparam INDEX_BITS = 6;
    localparam [31:0] NOP = 32'h0000_0013;

    // =========================================================================
    // 1. IF STAGE (PC +8, Dual-Word Instr Mem, Branch Predictor on Slot 0)
    // =========================================================================
    wire [31:0] pc_if, instr0_if, instr1_if;
    wire        pred_taken_if;
    wire [31:0] pred_target_if, pred_next_pc_if;
    wire [INDEX_BITS-1:0] pht_idx_if;
    wire [INDEX_BITS-1:0] ghr_if;
    wire [1:0]  ras_sp_if;
    wire [2:0]  ras_count_if;

    wire        redirect, flush_if_id, flush_id_ex;
    wire [31:0] redirect_pc;
    wire        ex_mispredict, id_false_hit;
    wire        stall;      // Load-use stall (depends only on Pipe 1)
    wire        dual_issue; // From ID issue checker
    wire        freeze = ((ISSUE_WIDTH == 2) && !dual_issue) || stall;

    // Forward declarations for predictor training from Pipe 0 EX
    wire        is_ctrl_ex_p0;
    wire        actual_taken_ex;
    wire [31:0] actual_target_ex;
    wire [1:0]  ctrl_type_ex;
    reg  [31:0] pc_ex;
    reg         valid_ex;
    reg  [INDEX_BITS-1:0] pht_idx_ex;
    reg  [1:0]  ras_sp_ex;
    reg  [2:0]  ras_count_ex;

    reg  [1:0]  ras_sp_id;
    reg  [2:0]  ras_count_id;

    pc_addr #(.ISSUE_WIDTH(ISSUE_WIDTH)) u_pc (
        .pc          (pc_if),
        .redirect    (redirect),
        .redirect_pc (redirect_pc),
        .pred_taken  (pred_taken_if),
        .pred_pc     (pred_target_if),
        .stall       (freeze),
        .clk         (clk),
        .reset       (reset),
        .new_pc      (pc_if)
    );

    branch_predictor #(
        .PRED_MODE   (PRED_MODE),
        .ISSUE_WIDTH (1),
        .INDEX_BITS  (INDEX_BITS)
    ) u_bp (
        .clk             (clk),
        .reset           (reset),
        .stall           (freeze),
        .pc_if           (pc_if),
        .pred_taken_if   (pred_taken_if),
        .pred_target_if  (pred_target_if),
        .pred_next_pc_if (pred_next_pc_if),
        .pht_idx_if      (pht_idx_if),
        .ghr_out         (ghr_if),
        .ras_sp_if       (ras_sp_if),
        .ras_count_if    (ras_count_if),
        .id_false_hit    (id_false_hit),
        .id_ras_sp       (ras_sp_id),
        .id_ras_count    (ras_count_id),
        .upd_en          (valid_ex && is_ctrl_ex_p0),
        .upd_pc          (pc_ex),
        .upd_type        (ctrl_type_ex),
        .upd_taken       (actual_taken_ex),
        .upd_target      (actual_target_ex),
        .upd_pht_idx     (pht_idx_ex),
        .ex_mispredict   (ex_mispredict),
        .ex_ras_sp       (ras_sp_ex),
        .ex_ras_count    (ras_count_ex)
    );

    instr_mem #(.N(100)) u_imem (
        .clk        (clk),
        .reset      (1'b0),
        .pc         (pc_if),
        .rd_wr      (1'b0),
        .write_data (32'b0),
        .read       (instr0_if),
        .read1      (instr1_if)
    );

    // ---------------- IF/ID DFF ----------------
    reg [31:0]           pc0_id, instr0_id;
    reg [31:0]           pc1_id, instr1_id;
    reg                  valid0_id; // Needed only by branch_checker
    reg                  pred_taken_id;
    reg [31:0]           pred_next_pc_id;
    reg [INDEX_BITS-1:0] pht_idx_id;

    always @(posedge clk) begin
        if (reset || flush_if_id) begin
            pc0_id          <= 32'b0;  instr0_id <= NOP; valid0_id <= 1'b0;
            pc1_id          <= 32'b0;  instr1_id <= NOP;
            pred_taken_id   <= 1'b0;
            pred_next_pc_id <= 32'b0;
            pht_idx_id      <= {INDEX_BITS{1'b0}};
            ras_sp_id       <= 2'd0;
            ras_count_id    <= 3'd0;
        end else if (!stall) begin
            if ((ISSUE_WIDTH == 2) && !dual_issue) begin
                // Slot 0 issued alone -> shift Slot 1 to Slot 0, put NOP in Slot 1
                pc0_id          <= pc1_id;
                instr0_id       <= instr1_id;
                valid0_id       <= 1'b1;
                pc1_id          <= 32'b0;
                instr1_id       <= NOP;
                pred_taken_id   <= 1'b0;
                pred_next_pc_id <= pc1_id + 32'd4;
                pht_idx_id      <= (PRED_MODE >= 2) ? (pc1_id[INDEX_BITS+1:2] ^ ghr_if)
                                                    :  pc1_id[INDEX_BITS+1:2];
                ras_sp_id       <= ras_sp_if;
                ras_count_id    <= ras_count_if;
            end else begin
                // Normal fetch of [PC, PC+4]
                pc0_id          <= pc_if;
                instr0_id       <= instr0_if;
                valid0_id       <= 1'b1;
                pc1_id          <= pc_if + 32'd4;
                instr1_id       <= ((ISSUE_WIDTH == 2) && !pred_taken_if) ? instr1_if : NOP;
                pred_taken_id   <= pred_taken_if;
                pred_next_pc_id <= pred_next_pc_if;
                pht_idx_id      <= pht_idx_if;
                ras_sp_id       <= ras_sp_if;
                ras_count_id    <= ras_count_if;
            end
        end
    end

    // =========================================================================
    // 2. ID STAGE (Dual Decoders + 4R2W RegFile + dual_issue & swap)
    // =========================================================================
    wire [6:0]  opcode0_id, func7_0_id, opcode1_id, func7_1_id;
    wire [2:0]  func3_0_id, func3_1_id;
    wire [4:0]  rs1_0_id, rs2_0_id, rd0_id, rs1_1_id, rs2_1_id, rd1_id;
    wire [31:0] imm0_id, imm1_id;
    wire        branch0_id, jal0_id, jalr0_id, load0_id, store0_id, wr0_id, is_imm0_id;
    wire        branch1_id, jal1_id, jalr1_id, load1_id, store1_id, wr1_id, is_imm1_id;
    wire [31:0] rs1_data0_id, rs2_data0_id, rs1_data1_id, rs2_data1_id;

    wire is_ctrl0_id = branch0_id | jal0_id | jalr0_id;
    wire is_ctrl1_id = branch1_id | jal1_id | jalr1_id;

    reg  [4:0]  rd_wb_p0, rd_wb_p1;
    reg         wr_wb_p0, wr_wb_p1;
    wire [31:0] wb_data_p0, wb_data_p1;

    decoder u_dec0 (
        .instr  (instr0_id),
        .opcode (opcode0_id), .branch (branch0_id), .jal    (jal0_id),   .jalr   (jalr0_id),
        .load   (load0_id),   .store  (store0_id),  .rs1    (rs1_0_id),  .rs2    (rs2_0_id),
        .rd     (rd0_id),     .wr     (wr0_id),     .func3  (func3_0_id),.func7  (func7_0_id),
        .imm    (imm0_id),    .is_imm (is_imm0_id)
    );

    decoder u_dec1 (
        .instr  (instr1_id),
        .opcode (opcode1_id), .branch (branch1_id), .jal    (jal1_id),   .jalr   (jalr1_id),
        .load   (load1_id),   .store  (store1_id),  .rs1    (rs1_1_id),  .rs2    (rs2_1_id),
        .rd     (rd1_id),     .wr     (wr1_id),     .func3  (func3_1_id),.func7  (func7_1_id),
        .imm    (imm1_id),    .is_imm (is_imm1_id)
    );

    reg_file u_rf (
        .clk         (clk),
        .reset       (reset),
        .reg_read1   (rs1_0_id),  .reg_read2   (rs2_0_id),
        .reg_read3   (rs1_1_id),  .reg_read4   (rs2_1_id),
        .read1       (rs1_data0_id), .read2    (rs2_data0_id),
        .read3       (rs1_data1_id), .read4    (rs2_data1_id),
        .reg_write0  (rd_wb_p0),  .wr0         (wr_wb_p0), .write_data0 (wb_data_p0),
        .reg_write1  (rd_wb_p1),  .wr1         (wr_wb_p1), .write_data1 (wb_data_p1)
    );

    // Load-use stall (depends only on Pipe 1)
    reg       load_ex_p1;
    reg [4:0] rd_ex_p1;

    assign stall = load_ex_p1 && (rd_ex_p1 != 5'd0) &&
                   ((rd_ex_p1 == rs1_0_id) || (rd_ex_p1 == rs2_0_id) ||
                    (rd_ex_p1 == rs1_1_id) || (rd_ex_p1 == rs2_1_id));

    wire waw_clash = wr0_id && wr1_id && (rd0_id != 5'd0) && (rd0_id == rd1_id);
    wire raw_clash = wr0_id && (rd0_id != 5'd0) &&
                     ((rd0_id == rs1_1_id) || (rd0_id == rs2_1_id));
    wire lsu_clash = (load0_id || store0_id) && (load1_id || store1_id);

    assign dual_issue = (ISSUE_WIDTH == 2) &&
                        !waw_clash && !raw_clash && !lsu_clash && !is_ctrl1_id;

    wire swap = load0_id || store0_id;

    // ---------------- ID/EX DFF Bus (Pipe 0 & Pipe 1) ----------------
    reg [31:0] rs1_data_ex_p0, rs2_data_ex_p0, imm_ex_p0, pred_next_pc_ex;
    reg [4:0]  rs1_ex_p0, rs2_ex_p0, rd_ex_p0;
    reg [6:0]  opcode_ex_p0, func7_ex_p0;
    reg [2:0]  func3_ex_p0;
    reg        branch_ex_p0, jal_ex_p0, jalr_ex_p0, wr_ex_p0, is_imm_ex_p0;

    reg [31:0] rs1_data_ex_p1, rs2_data_ex_p1, imm_ex_p1;
    reg [4:0]  rs1_ex_p1, rs2_ex_p1;
    reg [6:0]  opcode_ex_p1, func7_ex_p1;
    reg [2:0]  func3_ex_p1;
    reg        store_ex_p1, wr_ex_p1, is_imm_ex_p1;

    always @(posedge clk) begin
        if (reset || flush_id_ex || stall) begin
            pc_ex           <= 32'b0;  valid_ex        <= 1'b0;
            rs1_data_ex_p0  <= 32'b0;  rs2_data_ex_p0  <= 32'b0;  imm_ex_p0      <= 32'b0;
            rs1_ex_p0       <= 5'b0;   rs2_ex_p0       <= 5'b0;   rd_ex_p0       <= 5'b0;
            opcode_ex_p0    <= 7'b0;   func3_ex_p0     <= 3'b0;   func7_ex_p0    <= 7'b0;
            branch_ex_p0    <= 1'b0;   jal_ex_p0       <= 1'b0;   jalr_ex_p0     <= 1'b0;
            wr_ex_p0        <= 1'b0;   is_imm_ex_p0    <= 1'b0;
            pred_next_pc_ex <= 32'b0;  pht_idx_ex      <= {INDEX_BITS{1'b0}};
            ras_sp_ex       <= 2'd0;   ras_count_ex    <= 3'd0;

            rs1_data_ex_p1  <= 32'b0;  rs2_data_ex_p1  <= 32'b0;  imm_ex_p1      <= 32'b0;
            rs1_ex_p1       <= 5'b0;   rs2_ex_p1       <= 5'b0;   rd_ex_p1       <= 5'b0;
            opcode_ex_p1    <= 7'b0;   func3_ex_p1     <= 3'b0;   func7_ex_p1    <= 7'b0;
            load_ex_p1      <= 1'b0;   store_ex_p1     <= 1'b0;
            wr_ex_p1        <= 1'b0;   is_imm_ex_p1    <= 1'b0;
        end else begin
            // Pipe 0 gets Slot 0 (unless swapped -> gets Slot 1 if dual_issue, else NOP)
            if (!swap) begin
                pc_ex          <= pc0_id;        valid_ex       <= valid0_id;
                rs1_data_ex_p0 <= rs1_data0_id;  rs2_data_ex_p0 <= rs2_data0_id;  imm_ex_p0   <= imm0_id;
                rs1_ex_p0      <= rs1_0_id;      rs2_ex_p0      <= rs2_0_id;      rd_ex_p0    <= rd0_id;
                opcode_ex_p0   <= opcode0_id;    func3_ex_p0    <= func3_0_id;    func7_ex_p0 <= func7_0_id;
                branch_ex_p0   <= branch0_id;    jal_ex_p0      <= jal0_id;       jalr_ex_p0  <= jalr0_id;
                wr_ex_p0       <= wr0_id;        is_imm_ex_p0   <= is_imm0_id;
                pred_next_pc_ex<= pred_next_pc_id; pht_idx_ex   <= pht_idx_id;
                ras_sp_ex      <= ras_sp_id;     ras_count_ex   <= ras_count_id;
            end else if (dual_issue) begin
                pc_ex          <= pc1_id;        valid_ex       <= 1'b1;
                rs1_data_ex_p0 <= rs1_data1_id;  rs2_data_ex_p0 <= rs2_data1_id;  imm_ex_p0   <= imm1_id;
                rs1_ex_p0      <= rs1_1_id;      rs2_ex_p0      <= rs2_1_id;      rd_ex_p0    <= rd1_id;
                opcode_ex_p0   <= opcode1_id;    func3_ex_p0    <= func3_1_id;    func7_ex_p0 <= func7_1_id;
                branch_ex_p0   <= 1'b0;          jal_ex_p0      <= 1'b0;          jalr_ex_p0  <= 1'b0;
                wr_ex_p0       <= wr1_id;        is_imm_ex_p0   <= is_imm1_id;
                pred_next_pc_ex<= 32'b0;         pht_idx_ex     <= {INDEX_BITS{1'b0}};
                ras_sp_ex      <= 2'd0;          ras_count_ex   <= 3'd0;
            end else begin
                pc_ex          <= 32'b0;         valid_ex       <= 1'b0;
                rs1_data_ex_p0 <= 32'b0;         rs2_data_ex_p0 <= 32'b0;         imm_ex_p0   <= 32'b0;
                rs1_ex_p0      <= 5'b0;          rs2_ex_p0      <= 5'b0;          rd_ex_p0    <= 5'b0;
                opcode_ex_p0   <= 7'b0;          func3_ex_p0    <= 3'b0;          func7_ex_p0 <= 7'b0;
                branch_ex_p0   <= 1'b0;          jal_ex_p0      <= 1'b0;          jalr_ex_p0  <= 1'b0;
                wr_ex_p0       <= 1'b0;          is_imm_ex_p0   <= 1'b0;
                pred_next_pc_ex<= 32'b0;         pht_idx_ex     <= {INDEX_BITS{1'b0}};
                ras_sp_ex      <= 2'd0;          ras_count_ex   <= 3'd0;
            end

            // Pipe 1 gets Slot 0 if swapped, else Slot 1 if dual_issue, else NOP
            if (swap) begin
                rs1_data_ex_p1 <= rs1_data0_id;  rs2_data_ex_p1 <= rs2_data0_id;  imm_ex_p1   <= imm0_id;
                rs1_ex_p1      <= rs1_0_id;      rs2_ex_p1      <= rs2_0_id;      rd_ex_p1    <= rd0_id;
                opcode_ex_p1   <= opcode0_id;    func3_ex_p1    <= func3_0_id;    func7_ex_p1 <= func7_0_id;
                load_ex_p1     <= load0_id;      store_ex_p1    <= store0_id;
                wr_ex_p1       <= wr0_id;        is_imm_ex_p1   <= is_imm0_id;
            end else if (dual_issue) begin
                rs1_data_ex_p1 <= rs1_data1_id;  rs2_data_ex_p1 <= rs2_data1_id;  imm_ex_p1   <= imm1_id;
                rs1_ex_p1      <= rs1_1_id;      rs2_ex_p1      <= rs2_1_id;      rd_ex_p1    <= rd1_id;
                opcode_ex_p1   <= opcode1_id;    func3_ex_p1    <= func3_1_id;    func7_ex_p1 <= func7_1_id;
                load_ex_p1     <= load1_id;      store_ex_p1    <= store1_id;
                wr_ex_p1       <= wr1_id;        is_imm_ex_p1   <= is_imm1_id;
            end else begin
                rs1_data_ex_p1 <= 32'b0;         rs2_data_ex_p1 <= 32'b0;         imm_ex_p1   <= 32'b0;
                rs1_ex_p1      <= 5'b0;          rs2_ex_p1      <= 5'b0;          rd_ex_p1    <= 5'b0;
                opcode_ex_p1   <= 7'b0;          func3_ex_p1    <= 3'b0;          func7_ex_p1 <= 7'b0;
                load_ex_p1     <= 1'b0;          store_ex_p1    <= 1'b0;
                wr_ex_p1       <= 1'b0;          is_imm_ex_p1   <= 1'b0;
            end
        end
    end

    // =========================================================================
    // 3. EX STAGE (4-Way Forwarding + ALU Pipe 0 & ALU Pipe 1 + Branch Checker)
    // =========================================================================
    reg [31:0] alu_result_mem_p0, alu_result_mem_p1;
    reg [4:0]  rd_mem_p0, rd_mem_p1;
    reg        wr_mem_p0, wr_mem_p1;

    wire [31:0] alu0_in1 =
        (rs1_ex_p0 == 5'd0)                     ? 32'b0 :
        (wr_mem_p1 && (rd_mem_p1 == rs1_ex_p0)) ? alu_result_mem_p1 :
        (wr_mem_p0 && (rd_mem_p0 == rs1_ex_p0)) ? alu_result_mem_p0 :
        (wr_wb_p1  && (rd_wb_p1  == rs1_ex_p0)) ? wb_data_p1 :
        (wr_wb_p0  && (rd_wb_p0  == rs1_ex_p0)) ? wb_data_p0 : rs1_data_ex_p0;

    wire [31:0] rs2_fwd_p0 =
        (rs2_ex_p0 == 5'd0)                     ? 32'b0 :
        (wr_mem_p1 && (rd_mem_p1 == rs2_ex_p0)) ? alu_result_mem_p1 :
        (wr_mem_p0 && (rd_mem_p0 == rs2_ex_p0)) ? alu_result_mem_p0 :
        (wr_wb_p1  && (rd_wb_p1  == rs2_ex_p0)) ? wb_data_p1 :
        (wr_wb_p0  && (rd_wb_p0  == rs2_ex_p0)) ? wb_data_p0 : rs2_data_ex_p0;

    wire [31:0] alu0_in2 = is_imm_ex_p0 ? imm_ex_p0 : rs2_fwd_p0;

    wire [31:0] alu1_in1 =
        (rs1_ex_p1 == 5'd0)                     ? 32'b0 :
        (wr_mem_p1 && (rd_mem_p1 == rs1_ex_p1)) ? alu_result_mem_p1 :
        (wr_mem_p0 && (rd_mem_p0 == rs1_ex_p1)) ? alu_result_mem_p0 :
        (wr_wb_p1  && (rd_wb_p1  == rs1_ex_p1)) ? wb_data_p1 :
        (wr_wb_p0  && (rd_wb_p0  == rs1_ex_p1)) ? wb_data_p0 : rs1_data_ex_p1;

    wire [31:0] rs2_fwd_p1 =
        (rs2_ex_p1 == 5'd0)                     ? 32'b0 :
        (wr_mem_p1 && (rd_mem_p1 == rs2_ex_p1)) ? alu_result_mem_p1 :
        (wr_mem_p0 && (rd_mem_p0 == rs2_ex_p1)) ? alu_result_mem_p0 :
        (wr_wb_p1  && (rd_wb_p1  == rs2_ex_p1)) ? wb_data_p1 :
        (wr_wb_p0  && (rd_wb_p0  == rs2_ex_p1)) ? wb_data_p0 : rs2_data_ex_p1;

    wire [31:0] alu1_in2 = (is_imm_ex_p1 | load_ex_p1 | store_ex_p1) ? imm_ex_p1 : rs2_fwd_p1;

    wire [3:0]  alu_type_p0, alu_type_p1;
    wire [31:0] alu_result_ex_p0, alu_result_ex_p1;
    wire        alu_zero_p0, alu_zero_p1;

    alu_decoder u_alu_dec0 (.opcode(opcode_ex_p0), .func3(func3_ex_p0), .func7(func7_ex_p0), .alu_type(alu_type_p0));
    alu         u_alu0     (.A(alu0_in1), .B(alu0_in2), .alu_type(alu_type_p0), .S(alu_result_ex_p0), .zero(alu_zero_p0));

    alu_decoder u_alu_dec1 (.opcode(opcode_ex_p1), .func3(func3_ex_p1), .func7(func7_ex_p1), .alu_type(alu_type_p1));
    alu         u_alu1     (.A(alu1_in1), .B(alu1_in2), .alu_type(alu_type_p1), .S(alu_result_ex_p1), .zero(alu_zero_p1));

    reg branch_cond_ex;
    always @(*) begin
        case (func3_ex_p0)
            3'b000:  branch_cond_ex =  alu_zero_p0;
            3'b001:  branch_cond_ex = ~alu_zero_p0;
            3'b100:  branch_cond_ex =  alu_result_ex_p0[0];
            3'b101:  branch_cond_ex = ~alu_result_ex_p0[0];
            3'b110:  branch_cond_ex =  alu_result_ex_p0[0];
            3'b111:  branch_cond_ex = ~alu_result_ex_p0[0];
            default: branch_cond_ex = 1'b0;
        endcase
    end

    assign is_ctrl_ex_p0    = branch_ex_p0 | jal_ex_p0 | jalr_ex_p0;
    assign actual_taken_ex  = (branch_ex_p0 & branch_cond_ex) | jal_ex_p0 | jalr_ex_p0;
    assign actual_target_ex = jalr_ex_p0 ? {alu_result_ex_p0[31:1], 1'b0} : (pc_ex + imm_ex_p0);

    wire is_call_ex = (jal_ex_p0 | jalr_ex_p0) && (rd_ex_p0 == 5'd1);
    wire is_ret_ex  = jalr_ex_p0 && (rd_ex_p0 == 5'd0) && (rs1_ex_p0 == 5'd1) && (imm_ex_p0 == 32'd0);
    assign ctrl_type_ex = branch_ex_p0 ? 2'b00 :
                          is_call_ex   ? 2'b10 :
                          is_ret_ex    ? 2'b11 : 2'b01;

    branch_checker u_chk (
        .valid_id         (valid0_id),
        .pc_id            (pc0_id),
        .is_ctrl_id       (is_ctrl0_id),
        .pred_taken_id    (pred_taken_id),
        .stall            (stall),
        .valid_ex         (valid_ex),
        .pc_ex            (pc_ex),
        .is_ctrl_ex       (is_ctrl_ex_p0),
        .actual_taken_ex  (actual_taken_ex),
        .actual_target_ex (actual_target_ex),
        .pred_next_pc_ex  (pred_next_pc_ex),
        .ex_mispredict    (ex_mispredict),
        .id_false_hit     (id_false_hit),
        .redirect         (redirect),
        .redirect_pc      (redirect_pc),
        .flush_if_id      (flush_if_id),
        .flush_id_ex      (flush_id_ex)
    );

    wire [31:0] ex_wb_result_p0 = (jal_ex_p0 | jalr_ex_p0) ? (pc_ex + 32'd4) : alu_result_ex_p0;

    reg [31:0] perf_ctrl_cnt;
    reg [31:0] perf_mispred_cnt;
    always @(posedge clk) begin
        if (reset) begin
            perf_ctrl_cnt    <= 32'd0;
            perf_mispred_cnt <= 32'd0;
        end else begin
            if (valid_ex && is_ctrl_ex_p0)
                perf_ctrl_cnt <= perf_ctrl_cnt + 32'd1;
            if (ex_mispredict || id_false_hit)
                perf_mispred_cnt <= perf_mispred_cnt + 32'd1;
        end
    end

    // ---------------- EX/MEM DFF ----------------
    reg [31:0] rs2_data_mem_p1;
    reg [2:0]  func3_mem_p1;
    reg        load_mem_p1, store_mem_p1;

    always @(posedge clk) begin
        if (reset) begin
            alu_result_mem_p0 <= 32'b0; rd_mem_p0 <= 5'b0; wr_mem_p0 <= 1'b0;
            alu_result_mem_p1 <= 32'b0; rd_mem_p1 <= 5'b0; wr_mem_p1 <= 1'b0;
            rs2_data_mem_p1   <= 32'b0; func3_mem_p1 <= 3'b0;
            load_mem_p1       <= 1'b0;  store_mem_p1 <= 1'b0;
        end else begin
            alu_result_mem_p0 <= ex_wb_result_p0;
            rd_mem_p0         <= rd_ex_p0;
            wr_mem_p0         <= wr_ex_p0;

            alu_result_mem_p1 <= alu_result_ex_p1;
            rs2_data_mem_p1   <= rs2_fwd_p1;
            rd_mem_p1         <= ex_mispredict ? 5'd0 : rd_ex_p1;
            func3_mem_p1      <= func3_ex_p1;
            load_mem_p1       <= ex_mispredict ? 1'b0 : load_ex_p1;
            store_mem_p1      <= ex_mispredict ? 1'b0 : store_ex_p1;
            wr_mem_p1         <= ex_mispredict ? 1'b0 : wr_ex_p1;
        end
    end

    // =========================================================================
    // 4. MEM STAGE (DRAM on Pipe 1; Pipe 0 passes through)
    // =========================================================================
    wire [31:0] dram_out_mem_p1;

    data_mem #(.N(100)) u_dmem (
        .clk        (clk),
        .reset      (reset),
        .mem        (alu_result_mem_p1),
        .func3      (func3_mem_p1),
        .rd_wr      (store_mem_p1),
        .write_data (rs2_data_mem_p1),
        .read       (dram_out_mem_p1)
    );

    // ---------------- MEM/WB DFF ----------------
    reg [31:0] alu_result_wb_p0;
    reg [31:0] alu_result_wb_p1, dram_out_wb_p1;
    reg        load_wb_p1;

    always @(posedge clk) begin
        if (reset) begin
            alu_result_wb_p0 <= 32'b0; rd_wb_p0 <= 5'b0; wr_wb_p0 <= 1'b0;
            alu_result_wb_p1 <= 32'b0; dram_out_wb_p1 <= 32'b0;
            rd_wb_p1 <= 5'b0; load_wb_p1 <= 1'b0; wr_wb_p1 <= 1'b0;
        end else begin
            alu_result_wb_p0 <= alu_result_mem_p0;
            rd_wb_p0         <= rd_mem_p0;
            wr_wb_p0         <= wr_mem_p0;

            alu_result_wb_p1 <= alu_result_mem_p1;
            dram_out_wb_p1   <= dram_out_mem_p1;
            rd_wb_p1         <= rd_mem_p1;
            load_wb_p1       <= load_mem_p1;
            wr_wb_p1         <= wr_mem_p1;
        end
    end

    // =========================================================================
    // 5. WB STAGE
    // =========================================================================
    assign wb_data_p0 = alu_result_wb_p0;
    assign wb_data_p1 = load_wb_p1 ? dram_out_wb_p1 : alu_result_wb_p1;

    assign dbg_pc      = pc_if;
    assign dbg_instr   = instr0_if;
    assign dbg_alu     = alu_result_ex_p0;
    assign dbg_wb_data = wb_data_p0;
endmodule
