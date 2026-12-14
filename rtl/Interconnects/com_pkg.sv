package com_pkg;
    localparam int unsigned UART_CLK_FREQ_HZ = 50_000_000;
    localparam int unsigned UART_BAUD        = 9_600;

    localparam logic [7:0] REQUEST_SYNC = 8'hA5;
    localparam logic [7:0] OP_MULTIPLY  = 8'h01;
    localparam logic [7:0] OP_DIVIDE    = 8'h02;
    localparam logic [7:0] OP_MATRIX_MULTIPLY = 8'h03;

    function automatic logic [5:0] matrix_entries(input logic [7:0] dimension);
        case (dimension)
            8'd3: matrix_entries = 6'd9;
            8'd5: matrix_entries = 6'd25;
            8'd7: matrix_entries = 6'd49;
            default: matrix_entries = '0;
        endcase
    endfunction

    function automatic logic [4:0] operand_bytes(input logic [7:0] width);
        case (width)
            8'd8, 8'd16, 8'd32, 8'd64, 8'd128: operand_bytes = width[7:3];
            default: operand_bytes = '0;
        endcase
    endfunction
endpackage
