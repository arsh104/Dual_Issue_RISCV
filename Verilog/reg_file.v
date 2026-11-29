module reg_file (
    input  wire        clk,
    input  wire        reset,

    // 4 Read Ports (Slot 0 & Slot 1)
    input  wire [4:0]  reg_read1,
    input  wire [4:0]  reg_read2,
    input  wire [4:0]  reg_read3,
    input  wire [4:0]  reg_read4,
    output wire [31:0] read1,
    output wire [31:0] read2,
    output wire [31:0] read3,
    output wire [31:0] read4,

    // 2 Write Ports (Pipe 0 & Pipe 1)
    input  wire [4:0]  reg_write0,
    input  wire        wr0,
    input  wire [31:0] write_data0,

    input  wire [4:0]  reg_write1,
    input  wire        wr1,
    input  wire [31:0] write_data1
);
    reg [31:0] registers [0:31];
    integer i;

    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 32; i = i + 1)
                registers[i] <= 32'b0;
        end else begin
            if (wr0 && (reg_write0 != 5'd0))
                registers[reg_write0] <= write_data0;
            if (wr1 && (reg_write1 != 5'd0))
                registers[reg_write1] <= write_data1;
        end
    end

    assign read1 = (reg_read1 == 5'd0)                ? 32'b0 :
                   (wr1 && (reg_write1 == reg_read1)) ? write_data1 :
                   (wr0 && (reg_write0 == reg_read1)) ? write_data0 :
                   registers[reg_read1];

    assign read2 = (reg_read2 == 5'd0)                ? 32'b0 :
                   (wr1 && (reg_write1 == reg_read2)) ? write_data1 :
                   (wr0 && (reg_write0 == reg_read2)) ? write_data0 :
                   registers[reg_read2];

    assign read3 = (reg_read3 == 5'd0)                ? 32'b0 :
                   (wr1 && (reg_write1 == reg_read3)) ? write_data1 :
                   (wr0 && (reg_write0 == reg_read3)) ? write_data0 :
                   registers[reg_read3];

    assign read4 = (reg_read4 == 5'd0)                ? 32'b0 :
                   (wr1 && (reg_write1 == reg_read4)) ? write_data1 :
                   (wr0 && (reg_write0 == reg_read4)) ? write_data0 :
                   registers[reg_read4];
endmodule
