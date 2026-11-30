module matrix_arithmetic_tb #(parameter int N=3, W=8);
    timeunit 1ns;
    timeprecision 1ps;
    localparam int AW=2*W+$clog2(N);
    localparam int MAX_CYCLES=20*N*N*N+10;
    logic clk=0, rst=1, start=0;
    logic [W*N*N-1:0] a='0,b='0;
    wire [AW*N*N-1:0] result;
    wire done;
    int tests=0, latency=-1, ii=0, compute=-1, active_cycles=0;
    bench dut(.*);
    always #5 clk=~clk;

`ifdef SYSTOLIC_MATRIX
    always @(posedge clk) begin
        if (!rst && dut.dut.state==2) active_cycles++;
    end
`else
    always @(posedge clk) begin
        if (!rst && dut.dut.ra1.state==2) active_cycles++;
    end
`endif

    task automatic sample;
        @(posedge clk);
        #1;
    endtask

    function automatic logic [AW*N*N-1:0] reference(input logic [W*N*N-1:0] x,y);
        logic signed [AW-1:0] dot;
        logic signed [2*W-1:0] term;
        for (int row=0; row<N; row++)
            for (int col=0; col<N; col++) begin
                dot='0;
                for (int k=0; k<N; k++) begin
                    term=$signed(x[(row*N+k)*W +: W]) * $signed(y[(k*N+col)*W +: W]);
                    dot+=term;
                end
                reference[(row*N+col)*AW +: AW]=dot;
            end
    endfunction

    task automatic check(input logic [W*N*N-1:0] x,y);
        int elapsed;
        @(negedge clk);
        a=x; b=y; start=1;
        active_cycles=0;
        sample();
        @(negedge clk);
        start=0;
        elapsed=0;
        while (done !== 1'b1 && elapsed<MAX_CYCLES) begin
            sample();
            elapsed++;
        end
        if (done !== 1'b1 || result !== reference(x,y))
            $fatal(1,"Matrix case %0d failed at cycle %0d",tests,elapsed);
`ifdef SYSTOLIC_MATRIX
        if (active_cycles!=3*N-2) $fatal(1,"Measured %0d compute cycles",active_cycles);
`endif
        if (tests==0) begin
            latency=elapsed;
            compute=active_cycles;
        end else if (elapsed!=latency || active_cycles!=compute) begin
            $fatal(1,"Matrix transaction timing changed");
        end
        tests++;
        sample();
    endtask

    initial begin
        logic [W*N*N-1:0] identity, minimum, maximum, x, y;
        int seed;
        seed=271828;
        seed=$urandom(seed);
        identity='0;
        for (int i=0;i<N*N;i++) begin
            if (i/N==i%N) identity[i*W +: W]=W'(1);
            minimum[i*W +: W]={1'b1,{(W-1){1'b0}}};
            maximum[i*W +: W]={1'b0,{(W-1){1'b1}}};
            x[i*W +: W]=W'(i[0] ? i : -i);
        end
        repeat (4) sample();
        @(negedge clk);
        rst=0;
        repeat (3) sample();

        check(identity,x);
        check(x,identity);
        check(minimum,minimum);
        check(maximum,minimum);
        check('0,x);
        for (int t=0;t<20;t++) begin
            for (int i=0;i<N*N;i++) begin
                x[i*W +: W]=W'($urandom());
                y[i*W +: W]=W'($urandom());
            end
            check(x,y);
        end

        // Measure sustained throughput with stable operands. The directed
        // tests above change inputs for every separately issued request.
        @(negedge clk);
        start=1;
        repeat (MAX_CYCLES) begin
            sample();
            if (done === 1'b1) break;
        end
        if (done !== 1'b1 || result !== reference(a,b)) $fatal(1,"Matrix repeat first result");
        do begin sample(); ii++; end while (done === 1'b1 && ii<MAX_CYCLES);
        @(negedge clk);
        start=0;
        do begin sample(); ii++; end while (done !== 1'b1 && ii<MAX_CYCLES);
        if (done !== 1'b1 || result !== reference(a,b)) $fatal(1,"Matrix repeat next result");
        $display("RESULT tests=%0d compute=%0d latency=%0d ii=%0d",tests,compute,latency,ii);
        $finish;
    end
    initial begin
        #100ms;
        $fatal(1,"Matrix watchdog expired");
    end
endmodule

module systolic_mac_counter #(parameter int N=3)(
    input logic clk,rst,clear_acc,a_valid_in,b_valid_in
);
    int macs=0;
    bit live=0;
    always @(posedge clk) begin
        if (rst) begin
            macs=0;
            live=0;
        end else if (clear_acc) begin
            if (live && macs!=N) $fatal(1,"PE %m performed %0d of %0d MACs",macs,N);
            macs=0;
            live=1;
        end else if (a_valid_in && b_valid_in) begin
            macs++;
            if (macs>N) $fatal(1,"PE %m performed excess MACs");
        end
    end
    final begin
        if (live && macs!=N) $error("PE %m performed %0d of %0d MACs",macs,N);
    end
endmodule
`ifdef SYSTOLIC_BASELINE
bind systolic_pe systolic_mac_counter #(.N(N)) verify_macs(.*);
`endif
`ifdef SYSTOLIC_CUSTOM
bind systolic_pe_custom systolic_mac_counter #(.N(N)) verify_macs(.*);
`endif
