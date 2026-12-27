module systolic_matrix_mult_custom_tb;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int N = 3, W = 8;
    localparam int RESULT_W = 2*W + $clog2(N);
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
    logic clk = 0, rst = 1, start = 0;
    wire done;
    logic signed [W-1:0] matrix_A [0:N*N-1];
    logic signed [W-1:0] matrix_B [0:N*N-1];
    wire signed [RESULT_W-1:0] matrix_C [0:N*N-1];

    systolic_matrix_mult_custom #(.N(N), .W(W), .ACC_W(RESULT_W)) dut (
        .clk(clk), .rst(rst), .start(start),
        .matrix_A(matrix_A), .matrix_B(matrix_B),
        .done(done), .matrix_C(matrix_C)
    );

    always #5 clk = ~clk;

    initial begin
        matrix_A = A_VALUES;
        matrix_B = B_VALUES;
        repeat (2) @(negedge clk);
        rst = 0;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done === 1'b1);
        #1;
        for (int i = 0; i < N*N; i++) begin
            if (matrix_C[i] !== EXPECTED[i])
                $fatal(1, "C[%0d][%0d] expected %0d, got %0d",
                       i/N, i%N, EXPECTED[i], matrix_C[i]);
        end
        $display("PASS systolic_matrix_mult_custom_tb");
        $finish;
    end

    initial begin
        #50us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
