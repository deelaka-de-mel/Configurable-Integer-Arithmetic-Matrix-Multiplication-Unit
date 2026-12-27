module shift_and_add_multiplier_seq_tb;
    timeunit 1ns;
    timeprecision 1ps;

    logic clk = 0, rst = 1, start = 0;
    wire done;
    localparam int N = 8;
    logic [N-1:0] A, B;
    wire [2*N-1:0] result;
    localparam logic [2*N-1:0] EXPECTED = 5017;

    shift_and_add_multiplier_seq #(.N(N)) dut (
        .clk(clk), .rst(rst), .start(start),
        .A(A), .B(B),
        .done(done), .result(result)
    );

    always #5 clk = ~clk;

    initial begin
        A = 173;
        B = 29;
        repeat (2) @(negedge clk);
        rst = 0;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done === 1'b1);
        #1;
        if (result !== EXPECTED)
            $fatal(1, "Expected product %0d, got %0d", EXPECTED, result);
        $display("PASS shift_and_add_multiplier_seq_tb");
        $finish;
    end

    initial begin
        #2us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
