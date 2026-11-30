module restoring_division_stage #(
    parameter int W = 8
)(
    input  logic [2*W:0] aq,
    input  logic [W-1:0] divisor,
    output logic [2*W:0] next_aq
);
    logic [2*W:0] shifted;
    logic [W:0] trial;

    assign shifted = aq << 1;
    assign trial = shifted[2*W:W] - {1'b0, divisor};
    assign next_aq = trial[W]
        ? shifted
        : {trial, shifted[W-1:0] | {{(W-1){1'b0}}, 1'b1}};
endmodule
