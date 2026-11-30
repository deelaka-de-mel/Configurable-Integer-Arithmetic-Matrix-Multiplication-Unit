
module systolic_matrix_mult_custom #(
    parameter W = 8,
    parameter N = 3,
    parameter ACC_W = 2*W + $clog2(N)
)(
    input logic clk,
    input logic rst,
    input logic start,

    input logic signed [W-1:0] matrix_A [0:N*N-1],
    input logic signed [W-1:0] matrix_B [0:N*N-1],

    output logic signed [ACC_W-1:0] matrix_C [0:N*N-1],
    output logic done
);

    // ===========
    // Parameters
    // ===========

    localparam TOTAL_CYCLES = 3*N - 2;

    localparam COUNT_W = (TOTAL_CYCLES > 1) ?
                         $clog2(TOTAL_CYCLES) : 1;

    logic clear_acc;
    logic [COUNT_W-1:0] count;

    // =====
    // FSM
    // =====

    typedef enum logic [1:0] {
        IDLE,
        CLEAR,
        COMPUTE,
        DONE
    } state_t;

    state_t state, next_state;

    // Next-state and control logic
    always_comb begin

        clear_acc  = 1'b0;
        done       = 1'b0;
        next_state = state;

        case (state)

            IDLE: begin
                if (start)
                    next_state = CLEAR;
            end

            CLEAR: begin
                clear_acc = 1'b1;
                next_state = COMPUTE;
            end

            COMPUTE: begin
                if (count == TOTAL_CYCLES-1)
                    next_state = DONE;
            end

            DONE: begin
                done = 1'b1;
                next_state = IDLE;
            end

            default: next_state = IDLE;

        endcase
    end

    // State register
    always_ff @(posedge clk) begin
        if (rst)
            state <= IDLE;
        else
            state <= next_state;
    end

    // Computation counter
    always_ff @(posedge clk) begin

        if (rst)
            count <= '0;

        else if (state == CLEAR)
            count <= '0;

        else if (state == COMPUTE) begin
            if (count < TOTAL_CYCLES-1)
                count <= count + 1'b1;
        end

    end

    // =================================
    // PE interconnection signals
    // ========================================

    logic signed [W-1:0] a_data [0:N-1][0:N];
    logic signed [W-1:0] b_data [0:N][0:N-1];

    logic a_valid [0:N-1][0:N];
    logic b_valid [0:N][0:N-1];

    // =============
    // Input feeder
    // ==============

    always_comb begin

        for (int r = 0; r < N; r++) begin

            // Default: no valid operands
            a_valid[r][0] = 1'b0;
            b_valid[0][r] = 1'b0;

            a_data[r][0] = '0;
            b_data[0][r] = '0;

            if (state == COMPUTE) begin

                if (count >= r && count < r + N) begin

                    a_valid[r][0] = 1'b1;
                    b_valid[0][r] = 1'b1;

                    // Traverse row r of A
                    a_data[r][0] =
                        matrix_A[r*N + (count-r)];

                    // Traverse column r of B
                    b_data[0][r] =
                        matrix_B[(count-r)*N + r];

                end
            end
        end
    end

    // ======================
    // Systolic processing element array
    // =======================

    genvar i, j;

    generate

        for (i = 0; i < N; i++) begin : gen_row

            for (j = 0; j < N; j++) begin : gen_col

                systolic_pe_custom #(
                    .W(W),
                    .N(N),
                    .ACC_W(ACC_W)
                ) pe (

                    .clk(clk),
                    .rst(rst),
                    .clear_acc(clear_acc),

                    .a_in(a_data[i][j]),
                    .b_in(b_data[i][j]),

                    .a_out(a_data[i][j+1]),
                    .b_out(b_data[i+1][j]),

                    .a_valid_in(a_valid[i][j]),
                    .b_valid_in(b_valid[i][j]),

                    .a_valid_out(a_valid[i][j+1]),
                    .b_valid_out(b_valid[i+1][j]),

                    .c_out(matrix_C[i*N+j])

                );

            end
        end

    endgenerate

endmodule
