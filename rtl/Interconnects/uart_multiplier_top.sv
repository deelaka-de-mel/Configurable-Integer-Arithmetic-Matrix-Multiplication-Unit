module uart_multiplier_top #(
    parameter int unsigned CLK_FREQ = com_pkg::UART_CLK_FREQ_HZ,
    parameter int unsigned BAUD = com_pkg::UART_BAUD,
    parameter int unsigned BYTE_TIMEOUT_CYCLES = CLK_FREQ / 10,
    parameter int ARCHITECTURE = 0,
    parameter int SIZE = 8
)(
    input  logic clk, rst,
    input  logic uart_rx,
    output logic uart_tx
);
    import com_pkg::*;

    typedef enum logic [2:0] {RECEIVE, COMPUTE, PREPARE_BYTE, SEND_BYTE, WAIT_TX} state_t;
    state_t state;
    logic [7:0] rx_data, opcode, width, tx_data;
    logic rx_done, request_valid, request_start, mul_done, div_done, tx_start, tx_done;
    logic [7:0] active_opcode;
    logic operation_done;
    logic [127:0] operand_a, operand_b;
    logic [127:0] quotient, remainder;
    logic [255:0] product;
    logic [7:0] tx_byte_index, last_tx_byte, response_size;
    logic [4:0] operand_size, remainder_index;
    logic [2:0] matrix_dimension;
    logic matrix_write, matrix_write_b, matrix_done;
    logic [5:0] matrix_write_index, matrix_result_index;
    logic [7:0] matrix_element_count;
    logic [1:0] matrix_tx_byte;
    logic [23:0] matrix_result;

    rx #(.BAUD(BAUD), .CLK_FREQ(CLK_FREQ)) receiver (
        .clk(clk), .rst(rst), .i_rx(uart_rx), .o_rx_data(rx_data), .o_rx_done(rx_done)
    );

    decoder_rx #(.BYTE_TIMEOUT_CYCLES(BYTE_TIMEOUT_CYCLES)) decoder (
        .clk(clk), .rst(rst), .enable(state == RECEIVE),
        .data_in(rx_data), .byte_valid(rx_done), .request_valid(request_valid),
        .opcode(opcode), .width(width), .operand_a(operand_a), .operand_b(operand_b),
        .matrix_dimension(matrix_dimension), .matrix_write(matrix_write),
        .matrix_write_b(matrix_write_b), .matrix_write_index(matrix_write_index)
    );

    generate
        if (ARCHITECTURE == 0) begin : g_configurable
            assign request_start = (state == RECEIVE) && request_valid;
            configurable_multiplier multiplier (
                .clk(clk), .rst(rst), .mul_start(request_start && opcode == OP_MULTIPLY), .width(width),
                .operand_a(operand_a), .operand_b(operand_b), .mul_done(mul_done), .product(product)
            );

            configurable_divider divider (
                .clk(clk), .rst(rst), .div_start(request_start && opcode == OP_DIVIDE), .width(width),
                .dividend(operand_a), .divisor(operand_b), .div_done(div_done),
                .quotient(quotient), .remainder(remainder)
            );

            configurable_matrix_multiplier matrix_multiplier (
                .clk(clk), .rst(rst), .dimension(matrix_dimension),
                .operand_write(matrix_write), .operand_write_b(matrix_write_b),
                .operand_index(matrix_write_index), .operand_data(rx_data),
                .matrix_start(request_start && opcode == OP_MATRIX_MULTIPLY), .matrix_done(matrix_done),
                .result_index(matrix_result_index), .result_data(matrix_result)
            );

        end else begin : g_standalone
            localparam logic [7:0] EXPECTED_OPCODE = ARCHITECTURE <= 6 ? OP_MULTIPLY :
                ARCHITECTURE <= 9 ? OP_DIVIDE : OP_MATRIX_MULTIPLY;
            assign request_start = (state == RECEIVE) && request_valid &&
                opcode == EXPECTED_OPCODE &&
                ((EXPECTED_OPCODE == OP_MATRIX_MULTIPLY) ?
                    matrix_dimension == 3'(SIZE) : width == 8'(SIZE));

            uart_standalone_core #(.ARCHITECTURE(ARCHITECTURE), .SIZE(SIZE)) core (
                .clk(clk), .rst(rst), .start(request_start),
                .operand_a(operand_a), .operand_b(operand_b),
                .matrix_write(matrix_write && EXPECTED_OPCODE == OP_MATRIX_MULTIPLY &&
                    matrix_dimension == 3'(SIZE)),
                .matrix_write_b(matrix_write_b), .matrix_write_index(matrix_write_index),
                .matrix_result_index(matrix_result_index), .matrix_data(rx_data),
                .mul_done(mul_done), .div_done(div_done), .matrix_done(matrix_done),
                .product(product), .quotient(quotient), .remainder(remainder),
                .matrix_result(matrix_result)
            );
        end
    endgenerate

    assign operand_size = operand_bytes(width);
    assign matrix_element_count = {2'b0, matrix_entries({5'b0, matrix_dimension})};
    assign response_size = (opcode == OP_MATRIX_MULTIPLY)
        ? (matrix_element_count << 1) + matrix_element_count
        : {2'b0, operand_size, 1'b0};
    assign remainder_index = tx_byte_index[4:0] - operand_size;
    assign tx_start = (state == SEND_BYTE);

    always_comb begin
        case (active_opcode)
            OP_MULTIPLY: begin
                operation_done = mul_done;
                tx_data = product[{tx_byte_index[4:0], 3'b000} +: 8];
            end
            OP_DIVIDE: begin
                operation_done = div_done;
                if (tx_byte_index[4:0] < operand_size) tx_data = quotient[{tx_byte_index[3:0], 3'b000} +: 8];
                else tx_data = remainder[{remainder_index[3:0], 3'b000} +: 8];
            end
            OP_MATRIX_MULTIPLY: begin
                operation_done = matrix_done;
                tx_data = matrix_result[{matrix_tx_byte, 3'b000} +: 8];
            end
            default: begin
                operation_done = 1'b0;
                tx_data = '0;
            end
        endcase
    end

    tx #(.BAUD(BAUD), .CLK_FREQ(CLK_FREQ)) transmitter (
        .clk(clk), .rst(rst), .i_tx_start(tx_start), .i_tx_data(tx_data),
        .o_tx(uart_tx), .o_tx_done(tx_done)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= RECEIVE;
            active_opcode <= '0;
            tx_byte_index <= '0;
            last_tx_byte <= '0;
            matrix_result_index <= '0;
            matrix_tx_byte <= '0;
        end else begin
            case (state)
                RECEIVE: if (request_start) begin
                    active_opcode <= opcode;
                    last_tx_byte <= response_size - 8'd1;
                    state <= COMPUTE;
                end
                COMPUTE: if (operation_done) begin
                    tx_byte_index <= '0;
                    matrix_result_index <= '0;
                    matrix_tx_byte <= '0;
                    state <= PREPARE_BYTE;
                end
                // Allow the matrix memory's synchronous result read to finish.
                PREPARE_BYTE: state <= SEND_BYTE;
                SEND_BYTE: state <= WAIT_TX;
                WAIT_TX: if (tx_done) begin
                    if (tx_byte_index == last_tx_byte) state <= RECEIVE;
                    else begin
                        tx_byte_index <= tx_byte_index + 1'b1;
                        if (active_opcode == OP_MATRIX_MULTIPLY) begin
                            if (matrix_tx_byte == 2'd2) begin
                                matrix_tx_byte <= '0;
                                matrix_result_index <= matrix_result_index + 6'd1;
                            end else matrix_tx_byte <= matrix_tx_byte + 2'd1;
                        end
                        state <= PREPARE_BYTE;
                    end
                end
                default: state <= RECEIVE;
            endcase
        end
    end
endmodule
