module configurable_multiplier_tb;
    timeunit 1ns;
    timeprecision 1ps;

    logic clk = 0, rst = 1, mul_start = 0;
    wire mul_done;
    logic [7:0] width;
    logic [127:0] operand_a, operand_b;
    wire [255:0] product;

    configurable_multiplier dut (
        .clk(clk), .rst(rst), .mul_start(mul_start), .width(width),
        .operand_a(operand_a), .operand_b(operand_b),
        .mul_done(mul_done), .product(product)
    );

    always #5 clk = ~clk;

    initial begin
        width = 8'd8;
        operand_a = 128'd255;
        operand_b = 128'd13;
        repeat (2) @(negedge clk);
        rst = 0;
        mul_start = 1;
        @(negedge clk);
        mul_start = 0;
        wait (mul_done === 1'b1);
        #1;
        if (product !== 256'd3315)
            $fatal(1, "Expected product 3315, got %0d", product);
        $display("PASS configurable_multiplier_tb");
        $finish;
    end

    initial begin
        #2us;
        $fatal(1, "Timed out waiting for completion");
    end
endmodule
