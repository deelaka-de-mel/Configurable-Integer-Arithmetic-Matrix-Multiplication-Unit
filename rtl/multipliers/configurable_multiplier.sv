module configurable_multiplier (
    input  logic         clk, rst,
    input  logic         mul_start,
    input  logic [7:0]   width,
    input  logic [127:0] operand_a, operand_b,
    output logic         mul_done,
    output logic [255:0] product
);
    typedef enum logic [1:0] {IDLE, SELECT_CORE, WAIT_RADIX4} state_t;
    state_t state;
    logic [7:0] active_width;
    logic [127:0] latched_a, latched_b;
    logic [127:0] wallace_product [0:3];
    logic [259:0] radix4_product;
    logic radix4_start, radix4_done;

    // The signed, even-width Booth cores need two leading zero bits for unsigned operands.
    genvar index;
    generate
        for (index = 0; index < 4; index++) begin : g_wallace
            localparam int WIDTH = 8 << index;
            logic signed [2*(WIDTH+2)-1:0] full_product;

            radix4_booth_wallace #(.N(WIDTH+2)) core (
                .M({2'b00, latched_a[WIDTH-1:0]}),
                .Q({2'b00, latched_b[WIDTH-1:0]}),
                .result(full_product)
            );
            assign wallace_product[index] = {{(128-2*WIDTH){1'b0}}, full_product[2*WIDTH-1:0]}; //pads the product upto 128 bits
        end
    endgenerate

    assign radix4_start = (state == SELECT_CORE) && (active_width == 8'd128);

    radix4_booth #(.N(130)) core_128 (
        .clk(clk), .reset(rst), .start(radix4_start), .done(radix4_done),
        .M({2'b00, latched_a}), .Q({2'b00, latched_b}), .result(radix4_product)
    );

    always_ff @(posedge clk) begin
        mul_done <= 1'b0;
        if (rst) begin
            state <= IDLE;
            active_width <= '0;
            latched_a <= '0;
            latched_b <= '0;
            product <= '0;
        end else begin
            case (state)
                IDLE: if (mul_start && com_pkg::operand_bytes(width) != 0) begin
                    active_width <= width;
                    latched_a <= operand_a;
                    latched_b <= operand_b;
                    state <= SELECT_CORE;
                end
                SELECT_CORE: begin
                    if (radix4_start) state <= WAIT_RADIX4;
                    else begin
                        case (active_width)
                            8'd8:  product <= {128'b0, wallace_product[0]};
                            8'd16: product <= {128'b0, wallace_product[1]};
                            8'd32: product <= {128'b0, wallace_product[2]};
                            8'd64: product <= {128'b0, wallace_product[3]};
                            default: product <= '0;
                        endcase
                        mul_done <= 1'b1;
                        state <= IDLE;
                    end
                end
                WAIT_RADIX4: if (radix4_done) begin
                    product <= radix4_product[255:0];
                    mul_done <= 1'b1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
