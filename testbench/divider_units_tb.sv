module restoring_division_stage_tb;
    timeunit 1ns;
    timeprecision 1ps;
    localparam int W=4;
    logic [2*W:0] aq,next_aq;
    logic [W-1:0] divisor;
    int checks=0;
    restoring_division_stage #(.W(W)) dut(.*);

    task automatic check(input int partial_r, low, d);
        int incoming,expected_r,quotient_bit;
        logic [W-1:0] expected_q;
        logic [2*W:0] expected;
        aq={(W+1)'(partial_r),W'(low)};
        divisor=W'(d);
        incoming=2*partial_r+(low>>(W-1));
        expected_r=d==0 ? incoming : incoming%d;
        quotient_bit=d==0 ? 1 : incoming/d;
        expected_q=W'((low<<1)|quotient_bit);
        expected={(W+1)'(expected_r),expected_q};
        #1;
        if (next_aq !== expected)
            $fatal(1,"AQ %h divisor %h returned %h expected %h",aq,divisor,next_aq,expected);
        checks++;
    endtask

    initial begin
        for (int d=0; d<16; d++)
            for (int r=0; r<(d==0 ? 16 : d); r++)
                for (int low=0; low<16; low++)
                    check(r,low,d);
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end
endmodule

module registered_unrolled_divider_tb;
    timeunit 1ns;
    timeprecision 1ps;
    localparam int W=8;
    logic clk=0,rst=1,start=0;
    logic [W-1:0] a='0,b='0;
    logic [2*W-1:0] result;
    logic done;
    bit pending=0;
    logic [2*W-1:0] pending_result;
    int checks=0;
    registered_unrolled_divider #(.W(W)) dut(.*);
    always #5 clk=~clk;

    task automatic step(input bit reset_value, request, input logic [W-1:0] x,y);
        logic [W-1:0] q,r;
        @(negedge clk);
        rst=reset_value;
        start=request;
        a=x;
        b=y;
        @(posedge clk);
        #1;
        if (done !== (pending && !reset_value))
            $fatal(1,"Wrong done for reset=%b request=%b pending=%b",reset_value,request,pending);
        if (done && result !== pending_result)
            $fatal(1,"Pipelined division returned %h expected %h",result,pending_result);
        pending=request && !reset_value;
        q=y==0 ? '1 : x/y;
        r=y==0 ? x : x%y;
        pending_result={q,r};
        checks++;
    endtask

    initial begin
        step(1,1,81,9);
        step(0,1,255,1);
        step(0,1,13,5);
        step(0,1,64,0);
        step(0,0,7,7);
        step(0,1,33,2);
        step(1,0,0,0); // Cancel an accepted request at its completion edge.
        step(0,0,0,0);
        step(0,1,0,9);
        step(0,0,3,7);
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end

    initial begin
        #1us;
        $fatal(1,"Registered divider simulation timeout");
    end
endmodule
