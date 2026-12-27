module seq_nonrestoring_divider_tb;
    timeunit 1ns;
    timeprecision 1ps;

    logic clk = 0, rst = 1, start = 0;
    wire done;
    localparam int W = 8;
    logic [W-1:0] dividend, divisor;
    wire [W-1:0] quotient, remainder;

    seq_nonrestoring_divider #(.W(W)) dut (
        .clk(clk), .rst(rst), .start(start),
        .dividend(dividend), .divisor(divisor),
        .done(done), .quotient(quotient), .remainder(remainder)
    );

    always #5 clk = ~clk;

    initial begin
        dividend = 8'd201;
        divisor = 8'd13;
        repeat (2) @(negedge clk);
        rst = 0;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done === 1'b1);
        #1;
        if (quotient !== 8'd15 || remainder !== 8'd6)
            $fatal(1, "Expected quotient 15, remainder 6; got %0d, %0d",
                   quotient, remainder);
        $display("PASS seq_nonrestoring_divider_tb");
        $finish;
    end

    initial begin
        #2us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
