module config_matrix_mult_tb;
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
    logic clk = 0, reset = 1, start = 0;
    wire done;
    logic signed [W-1:0] A [0:N-1][0:N-1];
    logic signed [W-1:0] B [0:N-1][0:N-1];
    wire signed [RESULT_W-1:0] result [0:N-1][0:N-1];

    config_matrix_mult #(.N(N), .W(W), .ACC_W(RESULT_W)) dut (
        .clk(clk), .reset(reset), .start(start),
        .A(A), .B(B),
        .done(done), .result(result)
    );

    always #5 clk = ~clk;

    initial begin
        for (int i = 0; i < N*N; i++) begin
            A[i/N][i%N] = A_VALUES[i];
            B[i/N][i%N] = B_VALUES[i];
        end
        repeat (2) @(negedge clk);
        reset = 0;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done === 1'b1);
        #1;
        for (int i = 0; i < N*N; i++) begin
            if (result[i/N][i%N] !== EXPECTED[i])
                $fatal(1, "C[%0d][%0d] expected %0d, got %0d",
                       i/N, i%N, EXPECTED[i], result[i/N][i%N]);
        end
        $display("PASS config_matrix_mult_tb");
        $finish;
    end

    initial begin
        #50us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
