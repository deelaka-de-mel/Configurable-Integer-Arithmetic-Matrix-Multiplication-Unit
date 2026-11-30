module scalar_arithmetic_tb #(
    parameter int W=8,
    parameter bit DIVIDE=0, SIGNED_MODE=0, COMBINATIONAL=0, EXHAUSTIVE=0
);
    timeunit 1ns;
    timeprecision 1ps;
    logic clk=0, rst=1, start=0;
    logic [W-1:0] a='0, b='0;
    wire [2*W-1:0] result;
    wire done;
    logic [W-1:0] edges [0:9];
    int tests=0, latency=-1, ii=0, compute=-1, active_cycles=0;
    bench dut(.*);
    always #5 clk=~clk;

    task automatic sample;
        @(posedge clk);
        #1;
    endtask

    function automatic logic [W-1:0] random_operand();
        logic [31:0] chunk;
        for (int i=0; i<W; i++) begin
            if (i%32==0) chunk=$urandom();
            random_operand[i]=chunk[i%32];
        end
    endfunction

    function automatic logic [2*W-1:0] reference(input logic [W-1:0] x,y);
        logic signed [2*W-1:0] sx,sy;
        logic [W-1:0] q,r;
        if (DIVIDE) begin
            q=y==0 ? '1 : x/y;
            r=y==0 ? x : x%y;
            return {q,r};
        end
        if (SIGNED_MODE) begin
            sx=$signed(x);
            sy=$signed(y);
            return sx*sy;
        end
        return x*y;
    endfunction

    task automatic check(input logic [W-1:0] x,y);
        int elapsed;
        logic [2*W-1:0] reconstructed;
        @(negedge clk);
        a=x; b=y; start=1;
        active_cycles=0;
        sample();
        @(negedge clk);
        start=0;
        elapsed=0;
        while (done !== 1'b1 && elapsed<2*W+15) begin
            sample();
            elapsed++;
        end
        if (done !== 1'b1 || result !== reference(x,y))
            $fatal(1,"Case %0d: %h, %h expected %h got %h at cycle %0d",
                   tests,x,y,reference(x,y),result,elapsed);
        if (DIVIDE && y!=0) begin
            reconstructed=result[2*W-1:W]*y+result[W-1:0];
            if (reconstructed !== {{W{1'b0}},x} || result[W-1:0]>=y)
                $fatal(1,"Quotient/remainder identity failed");
        end
        if (tests==0) begin
            latency=elapsed;
            compute=active_cycles;
        end else if (elapsed!=latency || active_cycles!=compute) begin
            $fatal(1,"Unexpected timing variation");
        end
        tests++;
        sample();
    endtask

`ifdef SCALAR_COMPUTE_STATE
    always @(posedge clk) begin
        if (!rst && dut.dut.state == `SCALAR_COMPUTE_STATE) active_cycles++;
    end
`endif

    initial begin
        int seed;
        seed=271828;
        seed=$urandom(seed);
        edges[0]='0;
        edges[1]=W'(1);
        edges[2]=W'(2);
        edges[3]=W'(3);
        edges[4]=W'(1)<<(W-1);
        edges[5]=edges[4]-1'b1;
        edges[6]=~W'(1);
        edges[7]='1;
        for (int i=0; i<W; i++) edges[8][i]=i%2!=0;
        edges[9]=~edges[8];

        repeat (4) sample();
        @(negedge clk);
        rst=0;
        repeat (3) sample();

        for (int x=0; x<10; x++)
            for (int y=0; y<10; y++) check(edges[x],edges[y]);
        for (int i=0; i<64; i++) check(random_operand(),random_operand());
        for (int i=0; i<W; i+=4) check(W'(1)<<i,edges[7]);
        if (EXHAUSTIVE)
            for (int x=0; x<256; x++)
                for (int y=0; y<256; y++) check(W'(x),W'(y));

        @(negedge clk);
        start=1;
        repeat (2*W+15) begin
            sample();
            if (done === 1'b1) break;
        end
        if (done !== 1'b1) $fatal(1,"Initial sustained-start request timed out");
        if (!COMBINATIONAL) begin
            do begin sample(); ii++; end while (done === 1'b1 && ii<2*W+15);
        end
        do begin sample(); ii++; end while (done !== 1'b1 && ii<2*W+15);
        if (done !== 1'b1 || result !== reference(a,b)) $fatal(1,"Consecutive result failed");

        @(negedge clk);
        start=0;
        rst=1;
        repeat (3) sample();
        if (done !== 1'b0) $fatal(1,"Reset failed to clear done");
        @(negedge clk);
        rst=0;
        repeat (3) sample();

        if (!COMBINATIONAL) begin
            @(negedge clk);
            start=1; a=edges[7]; b=edges[2];
            sample();
            @(negedge clk);
            start=0;
            repeat (3) sample();
            @(negedge clk);
            rst=1;
            repeat (3) sample();
            @(negedge clk);
            rst=0;
            repeat (latency+2) begin
                sample();
                if (done !== 1'b0) $fatal(1,"Cancelled operation produced a completion");
            end
            check(edges[7],edges[2]);
        end

        $display("RESULT tests=%0d compute=%0d latency=%0d ii=%0d",tests,compute,latency,ii);
        $finish;
    end
    initial begin
        #100ms;
        $fatal(1,"Simulation watchdog expired");
    end
endmodule
