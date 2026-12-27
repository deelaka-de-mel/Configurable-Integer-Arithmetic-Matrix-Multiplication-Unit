module radix4_booth_wallace_tb;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int N = 8;
    logic signed [N-1:0] M, Q;
    wire signed [2*N-1:0] result;
    localparam logic signed [2*N-1:0] EXPECTED = -481;

    radix4_booth_wallace #(.N(N)) dut (
        .M(M), .Q(Q), .result(result)
    );

    initial begin
        M = -37;
        Q = 13;
        #1;
        if (result !== EXPECTED)
            $fatal(1, "Expected product %0d, got %0d", EXPECTED, result);
        $display("PASS radix4_booth_wallace_tb");
        $finish;
    end
endmodule
