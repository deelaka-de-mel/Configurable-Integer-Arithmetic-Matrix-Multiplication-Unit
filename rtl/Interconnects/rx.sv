module rx #(
    parameter int unsigned BAUD = com_pkg::UART_BAUD,
    parameter int unsigned CLK_FREQ = com_pkg::UART_CLK_FREQ_HZ
)(
    input  logic       clk, i_rx, rst,
    output logic [7:0] o_rx_data,
    output logic       o_rx_done
);
    localparam int CLKS_PER_BIT = CLK_FREQ / BAUD;
    localparam int COUNT_WIDTH = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;
    localparam logic [COUNT_WIDTH-1:0] BIT_LAST = COUNT_WIDTH'(CLKS_PER_BIT - 1);
    localparam logic [COUNT_WIDTH-1:0] HALF_BIT = COUNT_WIDTH'(CLKS_PER_BIT / 2);

    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
    state_t state;
    logic rx_meta, rx_sync;
    logic [COUNT_WIDTH-1:0] clk_count;
    logic [2:0] bit_index;
    logic [7:0] rx_data;

    always_ff @(posedge clk) begin
        if (rst) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            rx_meta <= i_rx;
            rx_sync <= rx_meta;
        end
    end

    always_ff @(posedge clk) begin
        o_rx_done <= 1'b0;
        if (rst) begin
            state <= IDLE;
            clk_count <= '0;
            bit_index <= '0;
            rx_data <= '0;
            o_rx_data <= '0;
        end else begin
            case (state)
                IDLE: if (!rx_sync) state <= START;
                START: begin
                    if (clk_count == HALF_BIT) begin
                        clk_count <= '0;
                        state <= rx_sync ? IDLE : DATA;
                    end else clk_count <= clk_count + 1'b1;
                end
                DATA: begin
                    if (clk_count == BIT_LAST) begin
                        clk_count <= '0;
                        rx_data[bit_index] <= rx_sync;
                        bit_index <= bit_index + 1'b1;
                        if (bit_index == 3'd7) state <= STOP;
                    end else clk_count <= clk_count + 1'b1;
                end
                STOP: begin
                    if (clk_count == BIT_LAST) begin
                        clk_count <= '0;
                        state <= IDLE;
                        if (rx_sync) begin
                            o_rx_data <= rx_data;
                            o_rx_done <= 1'b1;
                        end
                    end else clk_count <= clk_count + 1'b1;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
