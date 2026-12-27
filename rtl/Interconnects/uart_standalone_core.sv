module uart_standalone_core #(
    parameter int ARCHITECTURE = 1,
    parameter int SIZE = 8
)(
    input logic clk, rst, start,
    input logic [127:0] operand_a, operand_b,
    input logic matrix_write, matrix_write_b,
    input logic [5:0] matrix_write_index, matrix_result_index,
    input logic [7:0] matrix_data,
    output logic mul_done, div_done, matrix_done,
    output logic [255:0] product,
    output logic [127:0] quotient, remainder,
    output logic [23:0] matrix_result
);
    // Scalar IDs 1-6 multiply; 7-9 divide; 10-12 multiply matrices.
    generate
        if (ARCHITECTURE >= 1 && ARCHITECTURE <= 6) begin : g_multiply
            logic [2*SIZE-1:0] result;
            assign product = 256'(result);
            assign quotient = '0;
            assign remainder = '0;
            assign div_done = 1'b0;
            assign matrix_done = 1'b0;
            assign matrix_result = '0;

            if (ARCHITECTURE == 1 || ARCHITECTURE == 2 || ARCHITECTURE == 6) begin : g_comb
                logic [2*SIZE-1:0] comb_result;
                if (ARCHITECTURE == 1) begin : g_array
                    array_mult_configurable #(.N(SIZE)) core (
                        .a(operand_a[SIZE-1:0]), .b(operand_b[SIZE-1:0]), .result(comb_result)
                    );
                end else if (ARCHITECTURE == 2) begin : g_shift
                    shift_and_add_multiplier #(.N(SIZE)) core (
                        .A(operand_a[SIZE-1:0]), .B(operand_b[SIZE-1:0]), .result(comb_result)
                    );
                end else begin : g_wallace
                    logic [2*(SIZE+2)-1:0] full_result;
                    radix4_booth_wallace #(.N(SIZE+2)) core (
                        .M({2'b0, operand_a[SIZE-1:0]}), .Q({2'b0, operand_b[SIZE-1:0]}),
                        .result(full_result)
                    );
                    assign comb_result = full_result[2*SIZE-1:0];
                end
                always_ff @(posedge clk) begin
                    if (rst) begin
                        result <= '0;
                        mul_done <= 1'b0;
                    end else begin
                        mul_done <= start;
                        if (start) result <= comb_result;
                    end
                end
            end else if (ARCHITECTURE == 3) begin : g_shift_seq
                shift_and_add_multiplier_seq #(.N(SIZE)) core (
                    .clk(clk), .rst(rst), .start(start), .done(mul_done),
                    .A(operand_a[SIZE-1:0]), .B(operand_b[SIZE-1:0]), .result(result)
                );
            end else if (ARCHITECTURE == 4) begin : g_radix2
                logic [2*(SIZE+1)-1:0] full_result;
                radix2_booth #(.N(SIZE+1)) core (
                    .clk(clk), .reset(rst), .start(start), .done(mul_done),
                    .M({1'b0, operand_a[SIZE-1:0]}), .Q({1'b0, operand_b[SIZE-1:0]}),
                    .result(full_result)
                );
                assign result = full_result[2*SIZE-1:0];
            end else begin : g_radix4
                logic [2*(SIZE+2)-1:0] full_result;
                radix4_booth #(.N(SIZE+2)) core (
                    .clk(clk), .reset(rst), .start(start), .done(mul_done),
                    .M({2'b0, operand_a[SIZE-1:0]}), .Q({2'b0, operand_b[SIZE-1:0]}),
                    .result(full_result)
                );
                assign result = full_result[2*SIZE-1:0];
            end
        end else if (ARCHITECTURE >= 7 && ARCHITECTURE <= 9) begin : g_divide
            logic [SIZE-1:0] q, r;
            assign quotient = 128'(q);
            assign remainder = 128'(r);
            assign product = '0;
            assign mul_done = 1'b0;
            assign matrix_done = 1'b0;
            assign matrix_result = '0;

            if (ARCHITECTURE == 7) begin : g_unrolled
                logic [SIZE-1:0] comb_q, comb_r;
                unrolled_restoring_divider #(.W(SIZE)) core (
                    .dividend(operand_a[SIZE-1:0]), .divisor(operand_b[SIZE-1:0]),
                    .quotient(comb_q), .remainder(comb_r)
                );
                always_ff @(posedge clk) begin
                    if (rst) begin
                        q <= '0;
                        r <= '0;
                        div_done <= 1'b0;
                    end else begin
                        div_done <= start;
                        if (start) begin
                            q <= comb_q;
                            r <= comb_r;
                        end
                    end
                end
            end else if (ARCHITECTURE == 8) begin : g_restoring
                seq_restoring_divider #(.W(SIZE)) core (
                    .clk(clk), .rst(rst), .start(start), .done(div_done),
                    .dividend(operand_a[SIZE-1:0]), .divisor(operand_b[SIZE-1:0]),
                    .quotient(q), .remainder(r)
                );
            end else begin : g_nonrestoring
                seq_nonrestoring_divider #(.W(SIZE)) core (
                    .clk(clk), .rst(rst), .start(start), .done(div_done),
                    .dividend(operand_a[SIZE-1:0]), .divisor(operand_b[SIZE-1:0]),
                    .quotient(q), .remainder(r)
                );
            end
        end else begin : g_matrix
            localparam int ACC_W = 16 + $clog2(SIZE);
            logic signed [7:0] a [0:SIZE*SIZE-1];
            logic signed [7:0] b [0:SIZE*SIZE-1];
            wire signed [ACC_W-1:0] c [0:SIZE*SIZE-1];
            assign product = '0;
            assign quotient = '0;
            assign remainder = '0;
            assign mul_done = 1'b0;
            assign div_done = 1'b0;
            assign matrix_result = 24'($signed(c[matrix_result_index]));

            always_ff @(posedge clk) begin
                if (!rst && matrix_write && matrix_write_index < SIZE*SIZE) begin
                    if (matrix_write_b) b[matrix_write_index] <= matrix_data;
                    else a[matrix_write_index] <= matrix_data;
                end
            end

            if (ARCHITECTURE == 10) begin : g_serial
                wire signed [7:0] a_grid [0:SIZE-1][0:SIZE-1];
                wire signed [7:0] b_grid [0:SIZE-1][0:SIZE-1];
                wire signed [ACC_W-1:0] c_grid [0:SIZE-1][0:SIZE-1];
                genvar row, col;
                for (row = 0; row < SIZE; row++) begin : g_row
                    for (col = 0; col < SIZE; col++) begin : g_col
                        assign a_grid[row][col] = a[row*SIZE+col];
                        assign b_grid[row][col] = b[row*SIZE+col];
                        assign c[row*SIZE+col] = c_grid[row][col];
                    end
                end
                config_matrix_mult #(.N(SIZE), .W(8)) core (
                    .clk(clk), .reset(rst), .start(start), .done(matrix_done),
                    .A(a_grid), .B(b_grid), .result(c_grid)
                );
            end else if (ARCHITECTURE == 11) begin : g_systolic
                systolic_matrix_mult #(.N(SIZE), .W(8)) core (
                    .clk(clk), .rst(rst), .start(start), .done(matrix_done),
                    .matrix_A(a), .matrix_B(b), .matrix_C(c)
                );
            end else begin : g_systolic_custom
                systolic_matrix_mult_custom #(.N(SIZE), .W(8)) core (
                    .clk(clk), .rst(rst), .start(start), .done(matrix_done),
                    .matrix_A(a), .matrix_B(b), .matrix_C(c)
                );
            end
        end
    endgenerate
endmodule
