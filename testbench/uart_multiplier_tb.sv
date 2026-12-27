`timescale 1ns/1ps

module uart_multiplier_tb #(
    parameter int ARCHITECTURE = 0,
    parameter int SIZE = 8
);
    localparam int CLK_FREQ = 50_000_000;
    localparam int BAUD = 1_000_000;
    localparam time BIT_TIME = 1000ns;
    localparam int TIMEOUT_CYCLES = 1500;

    logic clk = 1'b0;
    logic rst = 1'b1;
    logic uart_rx = 1'b1;
    wire uart_tx;
    always #10ns clk = ~clk;

    uart_multiplier_top #(
        .CLK_FREQ(CLK_FREQ), .BAUD(BAUD), .BYTE_TIMEOUT_CYCLES(TIMEOUT_CYCLES),
        .ARCHITECTURE(ARCHITECTURE), .SIZE(SIZE)
    ) dut (.*);

    task automatic send_byte(input logic [7:0] value);
        uart_rx = 1'b0;
        #(BIT_TIME);
        for (int bit_index = 0; bit_index < 8; bit_index++) begin
            uart_rx = value[bit_index];
            #(BIT_TIME);
        end
        uart_rx = 1'b1;
        #(BIT_TIME);
    endtask

    task automatic receive_byte(output logic [7:0] value);
        @(negedge uart_tx);
        #(BIT_TIME / 2);
        if (uart_tx !== 1'b0) $fatal(1, "Invalid TX start bit");
        for (int bit_index = 0; bit_index < 8; bit_index++) begin
            #(BIT_TIME);
            value[bit_index] = uart_tx;
        end
        #(BIT_TIME);
        if (uart_tx !== 1'b1) $fatal(1, "Invalid TX stop bit");
    endtask

    task automatic check_request(
        input logic [7:0] opcode, width,
        input logic [127:0] operand_a, operand_b
    );
        logic [255:0] expected, received;
        logic [127:0] expected_quotient, expected_remainder;
        logic [7:0] response_byte;
        int operand_length;
        operand_length = int'(width) / 8;
        if (opcode == com_pkg::OP_DIVIDE) begin
            expected_quotient = operand_b == 0 ? '1 : operand_a / operand_b;
            expected_remainder = operand_b == 0 ? operand_a : operand_a % operand_b;
            expected = '0;
            for (int i = 0; i < operand_length; i++) begin
                expected[8*i +: 8] = expected_quotient[8*i +: 8];
                expected[8*(operand_length + i) +: 8] = expected_remainder[8*i +: 8];
            end
        end else expected = operand_a * operand_b;
        received = '0;

        fork
            begin
                send_byte(8'ha5);
                send_byte(opcode);
                send_byte(width);
                for (int i = 0; i < operand_length; i++) send_byte(operand_a[8*i +: 8]);
                for (int i = 0; i < operand_length; i++) send_byte(operand_b[8*i +: 8]);
            end
            begin
                for (int i = 0; i < 2*operand_length; i++) begin
                    receive_byte(response_byte);
                    received[8*i +: 8] = response_byte;
                end
            end
        join

        if (received !== expected) begin
            $fatal(1, "Opcode %h, width %0d: expected %h, received %h", opcode, width, expected, received);
        end
        // The monitor samples mid-stop. Give the transmitter time to finish it.
        #(BIT_TIME);
    endtask

    task automatic check_matrix(input int n, input bit use_limits);
        logic signed [7:0] matrix_a [0:48];
        logic signed [7:0] matrix_b [0:48];
        logic signed [23:0] expected, received;
        logic [7:0] response_byte;

        for (int i = 0; i < n*n; i++) begin
            matrix_a[i] = use_limits ? -8'sd128 : 8'(i*13 - 98);
            matrix_b[i] = use_limits ? (i % n == 0 ? 8'sd127 : -8'sd128) : 8'(76 - i*17);
        end
        fork
            begin
                send_byte(com_pkg::REQUEST_SYNC);
                send_byte(com_pkg::OP_MATRIX_MULTIPLY);
                send_byte(8'(n));
                for (int i = 0; i < n*n; i++) send_byte(matrix_a[i]);
                for (int i = 0; i < n*n; i++) send_byte(matrix_b[i]);
            end
            begin
                for (int row = 0; row < n; row++) begin
                    for (int col = 0; col < n; col++) begin
                        expected = '0;
                        for (int k = 0; k < n; k++) begin
                            expected += matrix_a[row*n+k] * matrix_b[k*n+col];
                        end
                        for (int i = 0; i < 3; i++) begin
                            receive_byte(response_byte);
                            received[8*i +: 8] = response_byte;
                        end
                        if (received !== expected) begin
                            $fatal(1, "Matrix %0dx%0d [%0d,%0d]: expected %h, received %h",
                                   n, n, row, col, expected, received);
                        end
                    end
                end
            end
        join
        #(BIT_TIME);
    endtask

    initial begin
        repeat (5) @(negedge clk);
        rst = 1'b0;

        if (ARCHITECTURE != 0) begin
            if (ARCHITECTURE <= 6) begin
                check_request(com_pkg::OP_MULTIPLY, 8'(SIZE), 128'( {SIZE{1'b1}} ), 128'd165);
                check_request(com_pkg::OP_MULTIPLY, 8'(SIZE), 128'd0, 128'd255);
            end else if (ARCHITECTURE <= 9) begin
                check_request(com_pkg::OP_DIVIDE, 8'(SIZE), 128'( {SIZE{1'b1}} ), 128'd10);
                check_request(com_pkg::OP_DIVIDE, 8'(SIZE), 128'd237, 128'd0);
            end else begin
                check_matrix(SIZE, 0);
                check_matrix(SIZE, 1);
            end
            $display("PASS: standalone architecture %0d, size %0d", ARCHITECTURE, SIZE);
            $finish;
        end

        // Reject an unsupported width, then recover from a truncated operand.
        send_byte(8'ha5);
        send_byte(8'h01);
        send_byte(8'd24);
        send_byte(8'ha5);
        send_byte(8'h01);
        send_byte(8'd64);
        send_byte(8'h55);
        repeat (TIMEOUT_CYCLES + 2) @(negedge clk);

        check_request(8'h01, 8'd8,   128'hff, 128'ha5);
        check_matrix(3, 0);
        check_request(8'h02, 8'd8,   128'd255, 128'd10);
        check_request(8'h01, 8'd16,  128'hfedc, 128'hcdef);
        check_request(8'h02, 8'd16,  128'd1000, 128'd7);
        check_request(8'h01, 8'd32,  128'hfedc_ba98, 128'hffff_ffff);
        check_request(8'h02, 8'd32,  128'hfedc_ba98, 128'h1234);
        check_request(8'h01, 8'd64,  128'hfedc_ba98_7654_3210, 128'hffff_ffff_ffff_ffff);
        check_request(8'h02, 8'd64,  128'hfedc_ba98_7654_3210, 128'h1234_5678);
        check_request(8'h01, 8'd128, 128'hfedc_ba98_7654_3210_0123_4567_89ab_cdef, '1);
        check_request(8'h02, 8'd128, 128'hfedc_ba98_7654_3210_0123_4567_89ab_cdef,
                      128'h0123_4567_89ab_cdef_0123_4567_89ab_cdef);
        check_request(8'h01, 8'd128, '1, '1);
        check_matrix(7, 1);
        for (int i = 0; i < 5; i++) check_request(8'h02, 8'(8 << i), 128'hfe, '0);
        // Ignore an unsupported dimension and recover from a partial matrix.
        send_byte(com_pkg::REQUEST_SYNC);
        send_byte(com_pkg::OP_MATRIX_MULTIPLY);
        send_byte(8'd4);
        send_byte(com_pkg::REQUEST_SYNC);
        send_byte(com_pkg::OP_MATRIX_MULTIPLY);
        send_byte(8'd7);
        send_byte(8'h80);
        repeat (TIMEOUT_CYCLES + 2) @(negedge clk);
        check_matrix(5, 0);
        check_matrix(3, 1);
        check_request(8'h01, 8'd8,   128'h0, 128'hff);
        $display("PASS: 17 scalar and 4 matrix UART requests, including width/size changes and division by zero");
        $finish;
    end

    initial begin
        #15ms;
        $fatal(1, "UART arithmetic test timed out");
    end
endmodule
