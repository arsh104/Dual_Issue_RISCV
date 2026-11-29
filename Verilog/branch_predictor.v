module branch_predictor #(
    parameter PRED_MODE   = 3, // 0=none, 1=bimodal, 2=gshare, 3=gshare+RAS
    parameter ISSUE_WIDTH = 1, // Single-slot lookup
    parameter INDEX_BITS  = 6  // 64 entries for BTB and PHT
)(
    input  wire                  clk,
    input  wire                  reset,
    input  wire                  stall,

    // IF-stage lookup
    input  wire [31:0]           pc_if,
    output reg                   pred_taken_if,
    output reg  [31:0]           pred_target_if,
    output wire [31:0]           pred_next_pc_if,
    output wire [INDEX_BITS-1:0] pht_idx_if,
    output wire [INDEX_BITS-1:0] ghr_out,
    output wire [1:0]            ras_sp_if,
    output wire [2:0]            ras_count_if,

    // ID-stage false-hit recovery for RAS
    input  wire                  id_false_hit,
    input  wire [1:0]            id_ras_sp,
    input  wire [2:0]            id_ras_count,

    // EX-stage training & mispredict recovery
    input  wire                  upd_en,
    input  wire [31:0]           upd_pc,
    input  wire [1:0]            upd_type,     // 00=COND, 01=JUMP, 10=CALL, 11=RET
    input  wire                  upd_taken,
    input  wire [31:0]           upd_target,
    input  wire [INDEX_BITS-1:0] upd_pht_idx,
    input  wire                  ex_mispredict,
    input  wire [1:0]            ex_ras_sp,
    input  wire [2:0]            ex_ras_count
);
    localparam ENTRIES  = (1 << INDEX_BITS);
    localparam TAG_BITS = 32 - INDEX_BITS - 2;

    localparam [1:0] BR_COND = 2'b00;
    localparam [1:0] BR_JUMP = 2'b01;
    localparam [1:0] BR_CALL = 2'b10;
    localparam [1:0] BR_RET  = 2'b11;

    // 1. BTB
    reg                btb_valid  [0:ENTRIES-1];
    reg [TAG_BITS-1:0] btb_tag    [0:ENTRIES-1];
    reg [31:0]         btb_target [0:ENTRIES-1];
    reg [1:0]          btb_type   [0:ENTRIES-1];

    // 2. Direction Predictor (PHT + GHR)
    reg [1:0]            pht [0:ENTRIES-1];
    reg [INDEX_BITS-1:0] ghr;

    // 3. 4-Entry Return Address Stack (RAS)
    reg [31:0] ras [0:3];
    reg [1:0]  ras_sp;    // Points to next free slot (top is ras_sp - 1)
    reg [2:0]  ras_count; // 0..4 valid entries

    wire [INDEX_BITS-1:0] if_idx  = pc_if[INDEX_BITS+1:2];
    wire [TAG_BITS-1:0]   if_tag  = pc_if[31:INDEX_BITS+2];
    wire                  btb_hit = btb_valid[if_idx] && (btb_tag[if_idx] == if_tag);
    wire [1:0]            if_type = btb_type[if_idx];
    wire [1:0]            ras_tos = ras_sp - 2'd1;

    // PHT index: PC-indexed for bimodal (mode 1), PC^GHR for gshare (modes 2 & 3)
    assign pht_idx_if   = (PRED_MODE >= 2) ? (if_idx ^ ghr) : if_idx;
    assign ghr_out      = ghr;
    assign ras_sp_if    = ras_sp;
    assign ras_count_if = ras_count;

    // Combinational IF prediction
    always @(*) begin
        pred_taken_if  = 1'b0;
        pred_target_if = pc_if + 32'd4;

        if (PRED_MODE != 0 && btb_hit) begin
            case (if_type)
                BR_COND: begin
                    pred_taken_if  = pht[pht_idx_if][1];
                    pred_target_if = btb_target[if_idx];
                end
                BR_JUMP, BR_CALL: begin
                    pred_taken_if  = 1'b1;
                    pred_target_if = btb_target[if_idx];
                end
                BR_RET: begin
                    pred_taken_if  = 1'b1;
                    pred_target_if = (PRED_MODE == 3 && ras_count != 3'd0)
                                     ? ras[ras_tos]
                                     : btb_target[if_idx];
                end
            endcase
        end
    end

    assign pred_next_pc_if = pred_taken_if ? pred_target_if : (pc_if + 32'd4);

    // Sequential updates (BTB, PHT, GHR, RAS)
    wire [INDEX_BITS-1:0] upd_idx = upd_pc[INDEX_BITS+1:2];
    wire [TAG_BITS-1:0]   upd_tag = upd_pc[31:INDEX_BITS+2];
    integer i;

    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < ENTRIES; i = i + 1) begin
                btb_valid[i]  <= 1'b0;
                btb_tag[i]    <= {TAG_BITS{1'b0}};
                btb_target[i] <= 32'b0;
                btb_type[i]   <= 2'b00;
                pht[i]        <= 2'b01; // Weakly not-taken
            end
            ghr       <= {INDEX_BITS{1'b0}};
            ras[0]    <= 32'b0;
            ras[1]    <= 32'b0;
            ras[2]    <= 32'b0;
            ras[3]    <= 32'b0;
            ras_sp    <= 2'd0;
            ras_count <= 3'd0;
        end else begin
            // --- Train BTB, PHT, and GHR on EX resolution ---
            if (upd_en && (PRED_MODE != 0)) begin
                btb_valid[upd_idx]  <= 1'b1;
                btb_tag[upd_idx]    <= upd_tag;
                btb_target[upd_idx] <= upd_target;
                btb_type[upd_idx]   <= upd_type;

                if (upd_type == BR_COND) begin
                    if (upd_taken) begin
                        if (pht[upd_pht_idx] != 2'b11)
                            pht[upd_pht_idx] <= pht[upd_pht_idx] + 2'b01;
                    end else begin
                        if (pht[upd_pht_idx] != 2'b00)
                            pht[upd_pht_idx] <= pht[upd_pht_idx] - 2'b01;
                    end
                    ghr <= {ghr[INDEX_BITS-2:0], upd_taken};
                end
            end

            // --- RAS update & recovery (Mode 3 only) ---
            if (PRED_MODE == 3) begin
                if (ex_mispredict) begin
                    // Restore RAS snapshot from EX instruction, then apply its own push/pop
                    if (upd_en && (upd_type == BR_CALL)) begin
                        ras[ex_ras_sp] <= upd_pc + 32'd4;
                        ras_sp         <= ex_ras_sp + 2'd1;
                        ras_count      <= (ex_ras_count < 3'd4) ? (ex_ras_count + 3'd1) : 3'd4;
                    end else if (upd_en && (upd_type == BR_RET) && (ex_ras_count != 3'd0)) begin
                        ras_sp    <= ex_ras_sp - 2'd1;
                        ras_count <= ex_ras_count - 3'd1;
                    end else begin
                        ras_sp    <= ex_ras_sp;
                        ras_count <= ex_ras_count;
                    end
                end else if (id_false_hit) begin
                    ras_sp    <= id_ras_sp;
                    ras_count <= id_ras_count;
                end else if (!stall && btb_hit) begin
                    // Speculative push/pop in IF
                    if (if_type == BR_CALL) begin
                        ras[ras_sp] <= pc_if + 32'd4;
                        ras_sp      <= ras_sp + 2'd1;
                        ras_count   <= (ras_count < 3'd4) ? (ras_count + 3'd1) : 3'd4;
                    end else if ((if_type == BR_RET) && (ras_count != 3'd0)) begin
                        ras_sp    <= ras_sp - 2'd1;
                        ras_count <= ras_count - 3'd1;
                    end
                end
            end
        end
    end
endmodule
