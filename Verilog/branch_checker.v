module branch_checker(
    // ID-stage false BTB hit inputs
    input  wire        valid_id,
    input  wire [31:0] pc_id,
    input  wire        is_ctrl_id,
    input  wire        pred_taken_id,
    input  wire        stall,

    // EX-stage resolution inputs
    input  wire        valid_ex,
    input  wire [31:0] pc_ex,
    input  wire        is_ctrl_ex,
    input  wire        actual_taken_ex,
    input  wire [31:0] actual_target_ex,
    input  wire [31:0] pred_next_pc_ex,

    // Outputs
    output wire        ex_mispredict,
    output wire        id_false_hit,
    output wire        redirect,
    output wire [31:0] redirect_pc,
    output wire        flush_if_id,
    output wire        flush_id_ex
);
    wire [31:0] actual_next_pc_ex = actual_taken_ex ? actual_target_ex : (pc_ex + 32'd4);

    // Priority 1: EX mispredict (direction or target mismatch)
    assign ex_mispredict = valid_ex && is_ctrl_ex && (pred_next_pc_ex != actual_next_pc_ex);

    // Priority 2: ID false hit (BTB predicted taken on a non-control instruction)
    assign id_false_hit  = !ex_mispredict && !stall && valid_id && pred_taken_id && !is_ctrl_id;

    assign redirect      = ex_mispredict | id_false_hit;
    assign redirect_pc   = ex_mispredict ? actual_next_pc_ex : (pc_id + 32'd4);
    assign flush_if_id   = ex_mispredict | id_false_hit;
    assign flush_id_ex   = ex_mispredict;
endmodule
