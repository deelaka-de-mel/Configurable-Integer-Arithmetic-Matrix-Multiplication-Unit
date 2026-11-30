module seq_restoring_divider #(
    parameter W = 8
)(
    input logic [W-1:0] dividend,
    input logic [W-1:0] divisor,
    input logic clk,
    input logic rst,
    input logic start,
    output logic done,
    output logic [W-1:0] quotient,
    output logic [W-1:0] remainder
);

    typedef enum logic [1:0] {
        IDLE,
        LOAD,
        COMPUTE,
        DONE
    } state_t;

    state_t state, next_state;

    logic [W:0] A;
    logic [W:0] next_A;
    logic [W-1:0] Q;
    logic [W-1:0] M;

    logic [2*W:0] AQ;

    assign A = AQ[2*W:W];
    assign Q = AQ[W-1:0];

    logic [$clog2(W)-1:0] count;

    //----------------------------------
    //state register
    always_ff @(posedge clk) begin
        if (rst) state <= IDLE;
        else state <= next_state;
    end
    //-----------------------------------

    //next state logic
    always_comb begin
        next_state = state;
        done = 1'b0;

        case (state)
            IDLE: begin
                next_state = (start)? LOAD : IDLE;
                done = 1'b0;
            end 
            LOAD: next_state = COMPUTE;
            COMPUTE : next_state = (count == W-1)? DONE : COMPUTE;
            DONE : begin
                next_state=IDLE;
                done = 1'b1;
            end
            default: next_state = IDLE;
        endcase
    end

    // counter incrementer
    always_ff @(posedge clk) begin
        if (rst) count <= 0;
        else begin
            case (state)
                IDLE: count <=0;
                COMPUTE : count <= count+1; 
                default:;
            endcase
        end
        
    end

    //computation
    logic [2*W:0] AQ_next;
    logic [2*W:0] shifted_AQ;
    // perform combinational ops during clock cycle
    always_comb begin
        shifted_AQ = AQ << 1;
        next_A = shifted_AQ[2*W:W] - M;

        if (!(next_A[W])) begin
            AQ_next = {next_A, shifted_AQ[W-1:1], {1'b1}};
        end
        else begin
            AQ_next = {shifted_AQ[2*W:W], shifted_AQ[W-1:1], {1'b0}};
        end
        
    end
    //update AQ
    always_ff @(posedge clk) begin
        if (rst) begin
            AQ <= '0;
            M <= '0;
        end

        else begin
            case (state)

                LOAD : begin
                    AQ <= {{(W+1){1'b0}},dividend};
                    M <= divisor;
                end

                COMPUTE : begin
                    AQ <= AQ_next;
                end

                default: ;
            endcase
        end 
    end

    assign quotient = Q;
    assign remainder = A;

endmodule