module configurable_matrix_multiplier (
    input  logic        clk, rst,
    input  logic        operand_write, operand_write_b,
    input  logic [5:0]  operand_index,
    input  logic [7:0]  operand_data,
    input  logic [2:0]  dimension,
    input  logic        matrix_start,
    output logic        matrix_done,
    input  logic [5:0]  result_index,
    output logic [23:0] result_data
);
    localparam int MAX_ENTRIES = 49;
    localparam int ACC_WIDTH = 19;

    typedef enum logic [1:0] {IDLE, READ_OPERANDS, ACCUMULATE, STORE_RESULT} state_t;
    state_t state;
    logic signed [7:0] matrix_a [0:MAX_ENTRIES-1];
    logic signed [7:0] matrix_b [0:MAX_ENTRIES-1];
    logic signed [ACC_WIDTH-1:0] matrix_c [0:MAX_ENTRIES-1];
    logic signed [7:0] a_value, b_value;
    logic signed [ACC_WIDTH-1:0] accumulator, result_value;
    logic [2:0] active_dimension, row, col, k, last_index;
    logic [5:0] row_base, a_index, b_index, c_index;

    assign last_index = active_dimension - 3'd1;
    assign a_index = row_base + {3'b0, k};
    assign result_data = {{(24-ACC_WIDTH){result_value[ACC_WIDTH-1]}}, result_value};

    // Each valid packet overwrites every active element before starting computation.
    always_ff @(posedge clk) begin
        if (!rst && state == IDLE && operand_write && operand_index < 6'd49) begin
            if (operand_write_b) matrix_b[operand_index] <= operand_data;
            else matrix_a[operand_index] <= operand_data;
        end
        if (state == READ_OPERANDS) begin
            a_value <= matrix_a[a_index];
            b_value <= matrix_b[b_index];
        end
        if (!rst && state == STORE_RESULT) matrix_c[c_index] <= accumulator;
        result_value <= matrix_c[result_index];
    end

    // Reuse the signed multiply-accumulate datapath from the systolic array.
    systolic_pe #(.W(8), .N(7), .ACC_W(ACC_WIDTH)) mac (
        .clk(clk), .rst(rst), .clear_acc(state == IDLE || state == STORE_RESULT),
        .a_valid_in(state == ACCUMULATE), .b_valid_in(state == ACCUMULATE),
        .a_in(a_value), .b_in(b_value), .c_out(accumulator),
        .a_valid_out(), .b_valid_out(), .a_out(), .b_out()
    );

    always_ff @(posedge clk) begin
        matrix_done <= 1'b0;
        if (rst) begin
            state <= IDLE;
            active_dimension <= '0;
            row <= '0;
            col <= '0;
            k <= '0;
            row_base <= '0;
            b_index <= '0;
            c_index <= '0;
        end else begin
            case (state)
                IDLE: if (matrix_start && com_pkg::matrix_entries({5'b0, dimension}) != 0) begin
                    active_dimension <= dimension;
                    row <= '0;
                    col <= '0;
                    k <= '0;
                    row_base <= '0;
                    b_index <= '0;
                    c_index <= '0;
                    state <= READ_OPERANDS;
                end
                READ_OPERANDS: state <= ACCUMULATE;
                ACCUMULATE: begin
                    if (k == last_index) state <= STORE_RESULT;
                    else begin
                        k <= k + 3'd1;
                        b_index <= b_index + {3'b0, active_dimension};
                        state <= READ_OPERANDS;
                    end
                end
                STORE_RESULT: begin
                    if (row == last_index && col == last_index) begin
                        matrix_done <= 1'b1;
                        state <= IDLE;
                    end else begin
                        c_index <= c_index + 6'd1;
                        k <= '0;
                        if (col == last_index) begin
                            row <= row + 3'd1;
                            row_base <= row_base + {3'b0, active_dimension};
                            col <= '0;
                            b_index <= '0;
                        end else begin
                            col <= col + 3'd1;
                            b_index <= {3'b0, col} + 6'd1;
                        end
                        state <= READ_OPERANDS;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
