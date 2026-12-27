module configurable_divider_tb;
    timeunit 1ns;
    timeprecision 1ps;

    logic clk = 0, rst = 1, div_start = 0;
    wire div_done;
    localparam int W = 128;
    logic [7:0] width;
    logic [W-1:0] dividend, divisor;
    wire [W-1:0] quotient, remainder;

    configurable_divider dut (
        .clk(clk), .rst(rst), .div_start(div_start), .width(width),
        .dividend(dividend), .divisor(divisor),
        .div_done(div_done), .quotient(quotient), .remainder(remainder)
    );

    always #5 clk = ~clk;

    initial begin
        width = 8'd16;
        dividend = 128'd1000;
        divisor = 128'd37;
        repeat (2) @(negedge clk);
        rst = 0;
        div_start = 1;
        @(negedge clk);
        div_start = 0;
        wait (div_done === 1'b1);
        #1;
        if (quotient !== 128'd27 || remainder !== 128'd1)
            $fatal(1, "Expected quotient 27, remainder 1; got %0d, %0d",
                   quotient, remainder);
        $display("PASS configurable_divider_tb");
        $finish;
    end

    initial begin
        #2us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
