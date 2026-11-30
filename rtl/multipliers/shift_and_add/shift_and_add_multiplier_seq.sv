module shift_and_add_multiplier_seq #(
    parameter int N = 4
)(
    input  logic             clk, rst, start,
    input  logic [N-1:0]     A, B,
    output logic [2*N-1:0]   result,
    output logic             done
);

    typedef enum logic [1:0] {IDLE, LOAD, CALCULATE, DONE} state_t;
    state_t state;

    logic [2*N:0] accumulator;
    logic [2*N:0] next_accumulator;   // purely combinational, no persistent "temp" reg
    logic [((N > 1) ? $clog2(N) : 1)-1:0] counter;

    // ---- Combinational: compute next_accumulator from current accumulator ----
    assign next_accumulator = accumulator[0]
        ? (accumulator + {{1'b0}, A, {N{1'b0}}}) >> 1
        : accumulator >> 1;

    // ---- Sequential: state register + accumulator/counter updates ----
    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            accumulator <= '0;
            counter <= '0;
            result <= '0;
            done <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: begin
                    if (start) state <= LOAD;
                end
                LOAD: begin
                    accumulator <= {{(N+1){1'b0}}, B};
                    counter     <= 0;
                    state       <= CALCULATE;
                end
                CALCULATE: begin
                    accumulator <= next_accumulator;
                    if (counter == N-1) state <= DONE;
                    else counter <= counter + 1'b1;
                end
                DONE: begin
                    result <= accumulator[2*N-1:0];
                    done <= 1'b1;
                    state  <= IDLE;
                end
            endcase
        end
    end

endmodule