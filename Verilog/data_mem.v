module data_mem #(parameter N=100)(
    input  wire        clk,
    input  wire        reset,
    input  wire [31:0] mem,
    input  wire [2:0]  func3,
    input  wire        rd_wr,
    input  wire [31:0] write_data,
    output reg  [31:0] read
);
    reg [31:0] memory_array [0:N-1];

    wire [31:0] loc      = mem >> 2;
    wire [1:0]  byte_off = mem[1:0];
    wire        in_range = (loc < N);
    integer i;

    wire [31:0] word = in_range ? memory_array[loc] : 32'b0;

    reg [7:0]  ld_byte;
    reg [15:0] ld_half;
    always @(*) begin
        case (byte_off)
            2'd0:    ld_byte = word[7:0];
            2'd1:    ld_byte = word[15:8];
            2'd2:    ld_byte = word[23:16];
            default: ld_byte = word[31:24];
        endcase
        ld_half = byte_off[1] ? word[31:16] : word[15:0];

        case (func3)
            3'b000:  read = {{24{ld_byte[7]}},  ld_byte};  // LB
            3'b001:  read = {{16{ld_half[15]}}, ld_half};  // LH
            3'b010:  read = word;                          // LW
            3'b100:  read = {24'b0, ld_byte};              // LBU
            3'b101:  read = {16'b0, ld_half};              // LHU
            default: read = word;
        endcase
    end

    reg [31:0] store_word;
    always @(*) begin
        store_word = word;
        case (func3[1:0])
            2'b00: begin // SB
                case (byte_off)
                    2'd0:    store_word[7:0]   = write_data[7:0];
                    2'd1:    store_word[15:8]  = write_data[7:0];
                    2'd2:    store_word[23:16] = write_data[7:0];
                    default: store_word[31:24] = write_data[7:0];
                endcase
            end
            2'b01: begin // SH
                if (byte_off[1]) store_word[31:16] = write_data[15:0];
                else             store_word[15:0]  = write_data[15:0];
            end
            default: store_word = write_data; // SW
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < N; i = i + 1)
                memory_array[i] <= 32'b0;
        end else if (rd_wr && in_range) begin
            memory_array[loc] <= store_word;
        end
    end
endmodule
