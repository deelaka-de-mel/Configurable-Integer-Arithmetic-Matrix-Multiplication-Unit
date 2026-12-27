module shift_and_add_multiplier_smoke_tb;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int N = 8;
    logic [N-1:0] A, B;
    wire [2*N-1:0] result;
    localparam logic [2*N-1:0] EXPECTED = 5017;

    shift_and_add_multiplier #(.N(N)) dut (
        .A(A), .B(B), .result(result)
    );

    initial begin
        A = 173;
        B = 29;
        #1;
        if (result !== EXPECTED)
            $fatal(1, "Expected product %0d, got %0d", EXPECTED, result);
        $display("PASS shift_and_add_multiplier_smoke_tb");
        $finish;
    end
endmodule
