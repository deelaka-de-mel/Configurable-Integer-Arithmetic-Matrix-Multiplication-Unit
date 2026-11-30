module array_product_tb #(
    parameter int W=4,
    parameter bit SIGNED_MODE=0
);
    timeunit 1ns;
    timeprecision 1ps;
    logic [W-1:0] a,b;
    logic [2*W-1:0] result;
    logic [2*W-1:0] expected;
    int checks=0;
`ifdef BOOTH_ARRAY_DRAFT
    booth_encoded_array_mult #(.N(W)) dut(.a(a),.b(b),.result(result));
`elsif BOOTH_COMB_DRAFT
    radix4_booth_comb dut(.M(a),.Q(b),.result(result));
`else
    array_mult #(.N(W)) dut(.a(a),.b(b),.result(result));
`endif

    initial begin
        for (int x=0; x<(1<<W); x++) begin
            for (int y=0; y<(1<<W); y++) begin
                a=W'(x);
                b=W'(y);
                if (SIGNED_MODE) expected=$signed(a)*$signed(b);
                else expected=a*b;
                #1;
                if (result !== expected)
                    $fatal(1,"Product a=%h b=%h expected=%h got=%h",a,b,expected,result);
                checks++;
            end
        end
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end
endmodule

module booth_encoder_tb;
    timeunit 1ns;
    timeprecision 1ps;
    logic [2:0] window;
    logic neg,sel1,sel2;
    int expected,decoded;
    booth_r4_encoder dut(.*);

    initial begin
        for (int i=0; i<8; i++) begin
            window=3'(i);
            expected=int'(window[0])+int'(window[1])-2*int'(window[2]);
            #1;
            if ($isunknown({neg,sel1,sel2}) || (sel1 && sel2))
                $fatal(1,"Invalid Booth encoding for window %b",window);
            decoded=(sel1 ? 1 : 0)+(sel2 ? 2 : 0);
            if (neg) decoded=-decoded;
            if (decoded != expected || neg !== (expected < 0))
                $fatal(1,"Booth window %b expected %0d got %0d",window,expected,decoded);
        end
        $display("UNIT_RESULT checks=8");
        $finish;
    end
endmodule

module wallace_compressor_tb;
    timeunit 1ns;
    timeprecision 1ps;
    localparam int W=4;
    logic [W-1:0] row_a,row_b,row_c,sum_row,carry_row;
    logic [W-1:0] expected_sum,expected_carry;
    int checks=0;
    wallace_compressor_3to2 #(.W(W)) dut(.*);

    initial begin
        for (int a=0; a<16; a++)
            for (int b=0; b<16; b++)
                for (int c=0; c<16; c++) begin
                    row_a=W'(a);
                    row_b=W'(b);
                    row_c=W'(c);
                    expected_sum=row_a^row_b^row_c;
                    expected_carry=((row_a&row_b)|(row_a&row_c)|(row_b&row_c))<<1;
                    #1;
                    if (sum_row !== expected_sum || carry_row !== expected_carry)
                        $fatal(1,"Wrong compression of %h,%h,%h",row_a,row_b,row_c);
                    if (W'(sum_row+carry_row) !== W'(a+b+c))
                        $fatal(1,"Compression changed the sum modulo the row width");
                    checks++;
                end
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end
endmodule
