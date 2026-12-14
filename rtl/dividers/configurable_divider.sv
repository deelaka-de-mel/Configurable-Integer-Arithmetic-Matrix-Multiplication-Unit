module configurable_divider (
    input  logic         clk, rst,
    input  logic         div_start,
    input  logic [7:0]   width,
    input  logic [127:0] dividend, divisor,
    output logic         div_done,
    output logic [127:0] quotient, remainder
);
    typedef enum logic [1:0] {IDLE, LAUNCH, WAIT_CORE} state_t;
    state_t state;
    logic [2:0] active_path;
    logic [127:0] latched_dividend, latched_divisor;
    logic [127:0] core_quotient [0:4];
    logic [127:0] core_remainder [0:4];
    logic [4:0] core_done;
    logic [7:0] quotient_8, remainder_8;

    unrolled_restoring_divider #(.W(8)) core_8 (
        .dividend(latched_dividend[7:0]), .divisor(latched_divisor[7:0]),
        .quotient(quotient_8), .remainder(remainder_8)
    );

    // Register the unrolled path before it reaches the shared result selector.
    logic [7:0] registered_quotient_8, registered_remainder_8;
    always_ff @(posedge clk) begin
        if (rst) begin
            registered_quotient_8 <= '0;
            registered_remainder_8 <= '0;
            core_done[0] <= 1'b0;
        end else begin
            core_done[0] <= (state == LAUNCH) && (active_path == 0);
            registered_quotient_8 <= quotient_8;
            registered_remainder_8 <= remainder_8;
        end
    end
    assign core_quotient[0] = {120'b0, registered_quotient_8};
    assign core_remainder[0] = {120'b0, registered_remainder_8};

    genvar index;
    generate
        for (index = 1; index < 5; index++) begin : g_sequential
            localparam int W = 8 << index;
            logic start;
            logic [W-1:0] core_q, core_r;

            assign start = (state == LAUNCH) && (active_path == 3'(index));
            assign core_quotient[index] = {{(128-W){1'b0}}, core_q};
            assign core_remainder[index] = {{(128-W){1'b0}}, core_r};

            // The unrolled implementations at 16 and 32 bits miss the 50 MHz target.
            if (W <= 32) begin : g_restoring
                seq_restoring_divider #(.W(W)) core (
                    .clk(clk), .rst(rst), .start(start), .done(core_done[index]),
                    .dividend(latched_dividend[W-1:0]), .divisor(latched_divisor[W-1:0]),
                    .quotient(core_q), .remainder(core_r)
                );
            end else begin : g_nonrestoring
                seq_nonrestoring_divider #(.W(W)) core (
                    .clk(clk), .rst(rst), .start(start), .done(core_done[index]),
                    .dividend(latched_dividend[W-1:0]), .divisor(latched_divisor[W-1:0]),
                    .quotient(core_q), .remainder(core_r)
                );
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        div_done <= 1'b0;
        if (rst) begin
            state <= IDLE;
            active_path <= '0;
            latched_dividend <= '0;
            latched_divisor <= '0;
            quotient <= '0;
            remainder <= '0;
        end else begin
            case (state)
                IDLE: if (div_start && com_pkg::operand_bytes(width) != 0) begin
                    case (width)
                        8'd8:   active_path <= 3'd0;
                        8'd16:  active_path <= 3'd1;
                        8'd32:  active_path <= 3'd2;
                        8'd64:  active_path <= 3'd3;
                        default: active_path <= 3'd4; // Validated 128-bit request.
                    endcase
                    latched_dividend <= dividend;
                    latched_divisor <= divisor;
                    state <= LAUNCH;
                end
                LAUNCH: state <= WAIT_CORE;
                WAIT_CORE: if (core_done[active_path]) begin
                    quotient <= core_quotient[active_path];
                    remainder <= core_remainder[active_path];
                    div_done <= 1'b1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
