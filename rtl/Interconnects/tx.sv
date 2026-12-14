module tx #(
    parameter int unsigned BAUD = com_pkg::UART_BAUD,
    parameter int unsigned CLK_FREQ = com_pkg::UART_CLK_FREQ_HZ
)(
    input  logic       clk, rst,
    input  logic       i_tx_start,
    input  logic [7:0] i_tx_data,
    output logic       o_tx,
    output logic       o_tx_done
);
    localparam int CLKS_PER_BIT = CLK_FREQ / BAUD;
    localparam int COUNT_WIDTH = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;
    localparam logic [COUNT_WIDTH-1:0] BIT_LAST = COUNT_WIDTH'(CLKS_PER_BIT - 1);

    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
    state_t state;
    logic [COUNT_WIDTH-1:0] clk_count;
    logic [2:0] bit_index;
    logic [7:0] tx_data;

    always_ff @(posedge clk) begin
        if (rst) o_tx <= 1'b1;
        else case (state)
            START: o_tx <= 1'b0;
            DATA: o_tx <= tx_data[bit_index];
            default: o_tx <= 1'b1;
        endcase
    end

    always_ff @(posedge clk) begin
        o_tx_done <= 1'b0;
        if (rst) begin
            state <= IDLE;
            clk_count <= '0;
            bit_index <= '0;
            tx_data <= '0;
        end else begin
            case (state)
                IDLE: if (i_tx_start) begin
                    tx_data <= i_tx_data;
                    state <= START;
                end
                START: begin
                    if (clk_count == BIT_LAST) begin
                        clk_count <= '0;
                        state <= DATA;
                    end else clk_count <= clk_count + 1'b1;
                end
                DATA: begin
                    if (clk_count == BIT_LAST) begin
                        clk_count <= '0;
                        bit_index <= bit_index + 1'b1;
                        if (bit_index == 3'd7) state <= STOP;
                    end else clk_count <= clk_count + 1'b1;
                end
                STOP: begin
                    if (clk_count == BIT_LAST) begin
                        clk_count <= '0;
                        state <= IDLE;
                        o_tx_done <= 1'b1;
                    end else clk_count <= clk_count + 1'b1;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
