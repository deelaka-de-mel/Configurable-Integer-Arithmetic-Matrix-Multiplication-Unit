module unrolled_restoring_divider_tb;
    timeunit 1ns;
    timeprecision 1ps;

    localparam int W = 8;
    logic [W-1:0] dividend, divisor;
    wire [W-1:0] quotient, remainder;

    unrolled_restoring_divider #(.W(W)) dut (
        .dividend(dividend), .divisor(divisor),
        .quotient(quotient), .remainder(remainder)
    );

    initial begin
        dividend = 8'd201;
        divisor = 8'd13;
        #1;
        if (quotient !== 8'd15 || remainder !== 8'd6)
            $fatal(1, "Expected quotient 15, remainder 6; got %0d, %0d",
                   quotient, remainder);
        $display("PASS unrolled_restoring_divider_tb");
        $finish;
    end
endmodule
