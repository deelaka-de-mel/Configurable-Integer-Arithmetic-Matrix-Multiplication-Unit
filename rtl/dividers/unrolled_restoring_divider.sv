module unrolled_restoring_divider #(
    parameter int W = 8
)(
    input  logic [W-1:0] dividend, divisor,
    output logic [W-1:0] quotient, remainder
);
    logic [2*W:0] aq [0:W];

    assign aq[0] = {{(W+1){1'b0}}, dividend};

    genvar i;
    generate
        for (i = 0; i < W; i = i + 1) begin : stages
            restoring_division_stage #(.W(W)) step (
                .aq(aq[i]), .divisor(divisor), .next_aq(aq[i+1])
            );
        end
    endgenerate

    // A zero divisor makes every subtraction succeed: quotient = all ones.
    assign quotient = aq[W][W-1:0];
    assign remainder = aq[W][2*W-1:W];
endmodule
