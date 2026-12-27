module radix2_booth_smoke_tb;
    timeunit 1ns;
    timeprecision 1ps;

    logic clk = 0, reset = 1, start = 0;
    wire done;
    localparam int N = 8;
    logic signed [N-1:0] M, Q;
    wire signed [2*N-1:0] result;
    localparam logic signed [2*N-1:0] EXPECTED = -481;

    radix2_booth #(.N(N)) dut (
        .clk(clk), .reset(reset), .start(start),
        .M(M), .Q(Q),
        .done(done), .result(result)
    );

    always #5 clk = ~clk;

    initial begin
        M = -37;
        Q = 13;
        repeat (2) @(negedge clk);
        reset = 0;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done === 1'b1);
        #1;
        if (result !== EXPECTED)
            $fatal(1, "Expected product %0d, got %0d", EXPECTED, result);
        $display("PASS radix2_booth_smoke_tb");
        $finish;
    end

    initial begin
        #2us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
