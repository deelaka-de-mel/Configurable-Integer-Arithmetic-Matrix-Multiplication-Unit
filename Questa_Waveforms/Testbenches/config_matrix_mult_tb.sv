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
wire [W-1:0] A_00 = A[0][0];
wire [W-1:0] A_01 = A[0][1];
wire [W-1:0] A_02 = A[0][2];
wire [W-1:0] A_10 = A[1][0];
wire [W-1:0] A_11 = A[1][1];
wire [W-1:0] A_12 = A[1][2];
wire [W-1:0] A_20 = A[2][0];
wire [W-1:0] A_21 = A[2][1];
wire [W-1:0] A_22 = A[2][2];
wire [W-1:0] B_00 = B[0][0];
wire [W-1:0] B_01 = B[0][1];
wire [W-1:0] B_02 = B[0][2];
wire [W-1:0] B_10 = B[1][0];
wire [W-1:0] B_11 = B[1][1];
wire [W-1:0] B_12 = B[1][2];
wire [W-1:0] B_20 = B[2][0];
wire [W-1:0] B_21 = B[2][1];
wire [W-1:0] B_22 = B[2][2];
wire [RESULT_W-1:0] C_00 = result[0][0];
wire [RESULT_W-1:0] C_01 = result[0][1];
wire [RESULT_W-1:0] C_02 = result[0][2];
wire [RESULT_W-1:0] C_10 = result[1][0];
wire [RESULT_W-1:0] C_11 = result[1][1];
wire [RESULT_W-1:0] C_12 = result[1][2];
wire [RESULT_W-1:0] C_20 = result[2][0];
wire [RESULT_W-1:0] C_21 = result[2][1];
wire [RESULT_W-1:0] C_22 = result[2][2];
endmodule
