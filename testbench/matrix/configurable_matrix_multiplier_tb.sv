module configurable_matrix_multiplier_tb;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int N = 3, W = 8;
    localparam int RESULT_W = 24;
    localparam logic signed [W-1:0] A_VALUES [0:N*N-1] = '{
          2,  -3,   1,
          4,   0,  -2,
         -1,   5,   3
    };
    localparam logic signed [W-1:0] B_VALUES [0:N*N-1] = '{
          3,   1,  -2,
         -2,   4,   0,
          1,  -3,   2
    };
    localparam logic signed [RESULT_W-1:0] EXPECTED [0:N*N-1] = '{
         13, -13,  -2,
         10,  10, -12,
        -10,  10,   8
    };
    logic clk = 0, rst = 1, matrix_start = 0;
    wire matrix_done;
    logic operand_write = 0, operand_write_b = 0;
    logic [5:0] operand_index = 0, result_index = 0;
    logic [7:0] operand_data = 0;
    logic [2:0] dimension = 3'd3;
    wire [RESULT_W-1:0] result_data;

    configurable_matrix_multiplier dut (
        .clk(clk), .rst(rst), .dimension(dimension),
        .operand_write(operand_write), .operand_write_b(operand_write_b),
        .operand_index(operand_index), .operand_data(operand_data),
        .matrix_start(matrix_start), .matrix_done(matrix_done),
        .result_index(result_index), .result_data(result_data)
    );

    always #5 clk = ~clk;

    initial begin
        repeat (2) @(negedge clk);
        rst = 0;

        // Load both matrices through the operand write port, one entry per clock.
        operand_write = 1;
        for (int i = 0; i < N*N; i++) begin
            operand_write_b = 0;
            operand_index = 6'(i);
            operand_data = A_VALUES[i];
            @(negedge clk);
            operand_write_b = 1;
            operand_data = B_VALUES[i];
            @(negedge clk);
        end
        operand_write = 0;

        matrix_start = 1;
        @(negedge clk);
        matrix_start = 0;
        wait (matrix_done === 1'b1);

        // The indexed result port registers the selected entry on the next clock.
        for (int i = 0; i < N*N; i++) begin
            @(negedge clk);
            result_index = 6'(i);
            @(posedge clk);
            #1;
            if (result_data !== EXPECTED[i])
                $fatal(1, "C[%0d][%0d] expected %0d, got %0d",
                       i/N, i%N, EXPECTED[i], $signed(result_data));
        end
        $display("PASS configurable_matrix_multiplier_tb");
        $finish;
    end

    initial begin
        #50us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
