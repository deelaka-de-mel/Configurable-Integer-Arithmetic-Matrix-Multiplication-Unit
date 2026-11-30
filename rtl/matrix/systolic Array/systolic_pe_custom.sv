module systolic_pe_custom #(
    parameter W = 8,
    parameter N = 3,
    parameter ACC_W = 2*W + $clog2(N)
)(
    input logic clk,
    input logic rst,
    input logic clear_acc,
    input logic a_valid_in,
    input logic b_valid_in,
    input logic signed [W-1:0] a_in,
    input logic signed [W-1:0] b_in,
    output logic a_valid_out,
    output logic b_valid_out,
    output logic signed [W-1:0] a_out,
    output logic signed [W-1:0] b_out,
    output logic signed [ACC_W-1 : 0] c_out
);

    logic signed [2*W-1:0] product;

    logic signed [ACC_W-1: 0] accumulator;

    // The repository's Booth-Wallace core uses pairs of multiplier bits.
    localparam int MULT_W = W + (W % 2);
    logic signed [MULT_W-1:0] multiplicand, multiplier;
    logic signed [2*MULT_W-1:0] full_product;

    assign multiplicand = a_in;
    assign multiplier = b_in;
    radix4_booth_wallace #(.N(MULT_W)) multiply (
        .M(multiplicand), .Q(multiplier), .result(full_product)
    );
    assign product = full_product[2*W-1:0];

    always_ff @(posedge clk) begin

        if (rst | clear_acc) begin
            accumulator <= '0;
            
        end

        else if (a_valid_in & b_valid_in) begin
            accumulator <= accumulator + product;
        end
    end

    always_ff @(posedge clk) begin

        if (rst) begin
            a_out <= '0;
            b_out <= '0;
            a_valid_out <= 1'b0;
            b_valid_out <= 1'b0;   
        end

        else begin
            a_valid_out <= a_valid_in;
            b_valid_out <= b_valid_in;

        if (a_valid_in) begin
            a_out <= a_in;
            end

        if (b_valid_in) begin
            b_out <= b_in;     
            end  
        end 
    end

    assign c_out = accumulator;

endmodule