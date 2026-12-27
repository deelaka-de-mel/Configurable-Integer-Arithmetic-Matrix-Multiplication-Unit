module array_mult_tb;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int N = 4;
    logic [N-1:0] a, b;
    wire [2*N-1:0] result;
    localparam logic [2*N-1:0] EXPECTED = 143;

    array_mult #(.N(N)) dut (
        .a(a), .b(b), .result(result)
    );

    initial begin
        a = 13;
        b = 11;
        #1;
        if (result !== EXPECTED)
            $fatal(1, "Expected product %0d, got %0d", EXPECTED, result);
        $display("PASS array_mult_tb");
        $finish;
    end
endmodule
