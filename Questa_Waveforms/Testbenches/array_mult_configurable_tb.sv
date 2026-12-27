module array_mult_configurable_tb;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int N = 8;
    logic [N-1:0] a, b;
    wire [2*N-1:0] result;
    localparam logic [2*N-1:0] EXPECTED = 5017;

    array_mult_configurable #(.N(N)) dut (
        .a(a), .b(b), .result(result)
    );

    initial begin
        a = 173;
        b = 29;
        #1;
        if (result !== EXPECTED)
            $fatal(1, "Expected product %0d, got %0d", EXPECTED, result);
        $display("PASS array_mult_configurable_tb");
        $finish;
    end
endmodule
