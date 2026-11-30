module seq_nonrestoring_divider #(
    parameter int W = 8
)(
    input  logic [W-1:0] dividend, divisor,
    input  logic clk, rst, start,
    output logic done,
    output logic [W-1:0] quotient, remainder
);
    localparam int COUNT_W = (W > 1) ? $clog2(W) : 1;
    typedef enum logic [1:0] {IDLE, COMPUTE, CORRECT} state_t;
    state_t state;
    logic [COUNT_W-1:0] count;
    logic [W-1:0] divisor_q, quotient_q;
    logic signed [W:0] partial, shifted, trial, corrected;

    assign shifted = {partial[W-1:0], quotient_q[W-1]};
    assign trial = partial[W]
        ? shifted + $signed({1'b0, divisor_q})
        : shifted - $signed({1'b0, divisor_q});
    assign corrected = partial[W] ? partial + $signed({1'b0, divisor_q}) : partial;

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done <= 1'b0;
            quotient <= '0;
            remainder <= '0;
            partial <= '0;
            divisor_q <= '0;
            quotient_q <= '0;
            count <= '0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: if (start) begin
                    partial <= '0;
                    quotient_q <= dividend;
                    divisor_q <= divisor;
                    count <= '0;
                    state <= COMPUTE;
                end
                COMPUTE: begin
                    partial <= trial;
                    quotient_q <= (quotient_q << 1) | {{(W-1){1'b0}}, ~trial[W]};
                    if (count == W-1) state <= CORRECT;
                    else count <= count + 1'b1;
                end
                CORRECT: begin
                    quotient <= quotient_q;
                    remainder <= corrected[W-1:0];
                    done <= 1'b1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
