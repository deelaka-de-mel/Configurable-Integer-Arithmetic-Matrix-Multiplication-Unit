module half_adder_tb;
    timeunit 1ns;
    timeprecision 1ps;
    logic x,y;
    logic sum,co;
    logic [1:0] expected;
    HalfAdder dut(.*);

    initial begin
        for (int vector=0; vector<4; vector++) begin
            {x,y}=2'(vector);
            expected={1'b0,x}+{1'b0,y};
            #1;
            if ({co,sum} !== expected)
                $fatal(1,"HalfAdder x=%b y=%b expected %b got %b",x,y,expected,{co,sum});
        end
        $display("UNIT_RESULT checks=4");
        $finish;
    end
endmodule

module full_adder_tb;
    timeunit 1ns;
    timeprecision 1ps;
    logic x,y,ci;
    logic sum,co;
    logic [1:0] expected;
    FullAdder dut(.*);

    initial begin
        for (int vector=0; vector<8; vector++) begin
            {x,y,ci}=3'(vector);
            expected={1'b0,x}+{1'b0,y}+{1'b0,ci};
            #1;
            if ({co,sum} !== expected)
                $fatal(1,"FullAdder inputs=%b expected %b got %b",{x,y,ci},expected,{co,sum});
        end
        $display("UNIT_RESULT checks=8");
        $finish;
    end
endmodule

module bit_serial_adder_tb #(parameter int N=4);
    timeunit 1ns;
    timeprecision 1ps;
    logic clk=0;
    logic rst=1;
    logic [N-1:0] a='0,b='0;
    logic done;
    logic [N:0] result;
    int checks=0;
    bit_serial_adder #(.N(N)) dut(.A(a),.B(b),.clk(clk),.rst(rst),.done(done),.result(result));
    always #5 clk=~clk;

    task automatic sample;
        @(posedge clk);
        #1;
    endtask

    task automatic check(input logic [N-1:0] x,y);
        @(negedge clk);
        rst=1;
        a=x;
        b=y;
        sample();
        if (done !== 0) $fatal(1,"Serial adder reset did not clear done");
        @(negedge clk);
        rst=0;

        // One load cycle, N adds, N-1 shifts and one DONE cycle.
        repeat (2*N) begin
            sample();
            if (done !== 0) $fatal(1,"Serial adder asserted done early");
        end
        sample();
        if (done !== 1 || result !== ({1'b0,x}+{1'b0,y}))
            $fatal(1,"Serial adder a=%h b=%h, done=%b result=%h",x,y,done,result);
        sample();
        if (done !== 1 || result !== ({1'b0,x}+{1'b0,y}))
            $fatal(1,"Serial adder did not retain its completed result");
        checks++;
    endtask

    initial begin
        for (int x=0; x<16; x++)
            for (int y=0; y<16; y++)
                check(N'(x),N'(y));
        check('1,'1);
        check('1,N'(1));
        check('0,'1);
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end

    initial begin
        #1ms;
        $fatal(1,"Serial adder simulation timeout");
    end
endmodule
