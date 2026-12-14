module decoder_rx #(
    parameter int unsigned BYTE_TIMEOUT_CYCLES = com_pkg::UART_CLK_FREQ_HZ / 10
)(
    input  logic         clk, rst,
    input  logic         enable,
    input  logic [7:0]   data_in,
    input  logic         byte_valid,
    output logic         request_valid,
    output logic [7:0]   opcode,
    output logic [7:0]   width,
    output logic [127:0] operand_a, operand_b,
    output logic [2:0]   matrix_dimension,
    output logic         matrix_write, matrix_write_b,
    output logic [5:0]   matrix_write_index
);
    import com_pkg::*;

    localparam int TIMEOUT_BITS = (BYTE_TIMEOUT_CYCLES > 1) ? $clog2(BYTE_TIMEOUT_CYCLES) : 1;
    localparam logic [TIMEOUT_BITS-1:0] TIMEOUT_LAST = TIMEOUT_BITS'(BYTE_TIMEOUT_CYCLES - 1);

    typedef enum logic [2:0] {SYNC, OPCODE, WIDTH_BYTE, READ_A, READ_B} state_t;
    state_t state;
    logic [TIMEOUT_BITS-1:0] idle_cycles;
    logic [5:0] byte_index, last_operand_byte;
    logic [4:0] incoming_size;
    logic [5:0] incoming_entries;
    logic matrix_request;

    assign incoming_size = operand_bytes(data_in);
    assign incoming_entries = matrix_entries(data_in);
    assign matrix_request = opcode == OP_MATRIX_MULTIPLY;
    assign matrix_write = !rst && enable && byte_valid && matrix_request &&
                          (state == READ_A || state == READ_B);
    assign matrix_write_b = state == READ_B;
    assign matrix_write_index = byte_index;

    always_ff @(posedge clk) begin
        request_valid <= 1'b0;
        if (rst) begin
            state <= SYNC;
            idle_cycles <= '0;
            byte_index <= '0;
            last_operand_byte <= '0;
            opcode <= '0;
            width <= '0;
            matrix_dimension <= '0;
            operand_a <= '0;
            operand_b <= '0;
        end else if (!enable) begin
            state <= SYNC;
            idle_cycles <= '0;
        end else if (byte_valid) begin
            idle_cycles <= '0;
            case (state)
                SYNC: if (data_in == REQUEST_SYNC) state <= OPCODE;
                OPCODE: begin
                    if (data_in == OP_MULTIPLY || data_in == OP_DIVIDE || data_in == OP_MATRIX_MULTIPLY) begin
                        opcode <= data_in;
                        state <= WIDTH_BYTE;
                    end
                    else if (data_in != REQUEST_SYNC) state <= SYNC;
                end
                WIDTH_BYTE: begin
                    if (matrix_request && incoming_entries != 0) begin
                        matrix_dimension <= data_in[2:0];
                        last_operand_byte <= incoming_entries - 6'd1;
                        byte_index <= '0;
                        state <= READ_A;
                    end else if (!matrix_request && incoming_size != 0) begin
                        width <= data_in;
                        last_operand_byte <= {1'b0, incoming_size} - 6'd1;
                        byte_index <= '0;
                        operand_a <= '0;
                        operand_b <= '0;
                        state <= READ_A;
                    end else if (data_in == REQUEST_SYNC) state <= OPCODE;
                    else state <= SYNC;
                end
                READ_A: begin
                    if (!matrix_request) operand_a[{byte_index[3:0], 3'b000} +: 8] <= data_in;
                    byte_index <= byte_index + 1'b1;
                    if (byte_index == last_operand_byte) begin
                        byte_index <= '0;
                        state <= READ_B;
                    end
                end
                READ_B: begin
                    if (!matrix_request) operand_b[{byte_index[3:0], 3'b000} +: 8] <= data_in;
                    byte_index <= byte_index + 1'b1;
                    if (byte_index == last_operand_byte) begin
                        request_valid <= 1'b1;
                        state <= SYNC;
                    end
                end
                default: state <= SYNC;
            endcase
        end else if (state != SYNC) begin
            if (idle_cycles == TIMEOUT_LAST) begin
                state <= SYNC;
                idle_cycles <= '0;
            end else idle_cycles <= idle_cycles + 1'b1;
        end
    end
endmodule
