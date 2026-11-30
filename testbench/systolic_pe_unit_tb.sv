module systolic_pe_unit_tb #(parameter int W=8, N=3);
    timeunit 1ns;
    timeprecision 1ps;
    localparam int ACC_W=2*W+$clog2(N);
    localparam logic signed [W-1:0] MINIMUM={1'b1,{(W-1){1'b0}}};
    localparam logic signed [W-1:0] MAXIMUM={1'b0,{(W-1){1'b1}}};
    logic clk=0,rst=1,clear_acc=0,a_valid_in=0,b_valid_in=0;
    logic a_valid_out,b_valid_out;
    logic signed [W-1:0] a_in='0,b_in='0,a_out,b_out;
    logic signed [ACC_W-1:0] c_out,expected_acc='0;
    logic signed [W-1:0] expected_a='0,expected_b='0;
    int checks=0;
`ifdef USE_CUSTOM_PE
    systolic_pe_custom #(.W(W),.N(N),.ACC_W(ACC_W)) dut(.*);
`else
    systolic_pe #(.W(W),.N(N),.ACC_W(ACC_W)) dut(.*);
`endif
    always #5 clk=~clk;

    task automatic step(input bit reset_value,clear_value,valid_a,valid_b,
                        input logic signed [W-1:0] operand_a,operand_b);
        logic signed [2*W-1:0] product;
        @(negedge clk);
        rst=reset_value;
        clear_acc=clear_value;
        a_valid_in=valid_a;
        b_valid_in=valid_b;
        a_in=operand_a;
        b_in=operand_b;
        product=operand_a*operand_b;
        if (reset_value || clear_value) expected_acc='0;
        else if (valid_a && valid_b) expected_acc+=product;
        if (reset_value) begin
            expected_a='0;
            expected_b='0;
        end else begin
            if (valid_a) expected_a=operand_a;
            if (valid_b) expected_b=operand_b;
        end

        @(posedge clk);
        #1;
        if (a_valid_out !== (valid_a && !reset_value) ||
            b_valid_out !== (valid_b && !reset_value) ||
            a_out !== expected_a || b_out !== expected_b || c_out !== expected_acc)
            $fatal(1,"PE check %0d: valid=%b%b a=%h b=%h acc=%h expected acc=%h",
                   checks,a_valid_out,b_valid_out,a_out,b_out,c_out,expected_acc);
        checks++;
    endtask

    initial begin
        int seed;
        seed=271828;
        seed=$urandom(seed);
        step(1,0,1,1,MINIMUM,MAXIMUM);
        repeat (N) step(0,0,1,1,MINIMUM,MINIMUM);
        step(0,0,1,0,MAXIMUM,MAXIMUM);
        step(0,0,0,1,MINIMUM,MAXIMUM);
        step(0,0,0,0,MINIMUM,MINIMUM);
        step(0,1,1,1,MAXIMUM,MAXIMUM);
        step(0,0,1,1,MINIMUM,MAXIMUM);
        step(1,1,0,0,MAXIMUM,MINIMUM);
        for (int i=0; i<128; i++)
            step(0,i%N==0,1'($urandom),1'($urandom),W'($urandom),W'($urandom));
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end

    initial begin
        #10us;
        $fatal(1,"PE simulation timeout");
    end
endmodule
