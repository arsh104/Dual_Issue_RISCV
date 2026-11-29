module pc_addr #(
    parameter ISSUE_WIDTH = 2
)(
    input  wire [31:0] pc,
    input  wire        redirect,
    input  wire [31:0] redirect_pc,
    input  wire        pred_taken,
    input  wire [31:0] pred_pc,
    input  wire        stall,
    input  wire        clk,
    input  wire        reset,
    output reg  [31:0] new_pc
);
    localparam [31:0] PC_STEP = (ISSUE_WIDTH == 2) ? 32'd8 : 32'd4;

    always @(posedge clk) begin
        if (reset)
            new_pc <= 32'b0;
        else if (redirect)
            new_pc <= redirect_pc;
        else if (!stall)
            new_pc <= pred_taken ? pred_pc : (pc + PC_STEP);
    end
endmodule
