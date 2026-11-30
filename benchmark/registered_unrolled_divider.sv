module registered_unrolled_divider #(
    parameter int W = 8
)(
    input  logic clk, rst, start,
    input  logic [W-1:0] a, b,
    output logic [2*W-1:0] result,
    output logic done
);
    logic [W-1:0] dividend, divisor, quotient, remainder;
    logic start_q;

    unrolled_restoring_divider #(.W(W)) core (
        .dividend(dividend), .divisor(divisor), .quotient(quotient), .remainder(remainder)
    );

    always_ff @(posedge clk) begin
        dividend <= a;
        divisor <= b;
        start_q <= start && !rst;
        done <= start_q && !rst;
        result <= {quotient, remainder};
    end
endmodule
