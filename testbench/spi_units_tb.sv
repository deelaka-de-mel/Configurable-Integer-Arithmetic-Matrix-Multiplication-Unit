interface spi_tb_bus;
    timeunit 1ns;
    timeprecision 1ps;
    logic sclk=0,cs=1,mosi=0;

    task automatic pulse(input bit data);
        mosi=data;
        #5;
        sclk=1;
        #5;
        sclk=0;
        #1;
    endtask

    task automatic send_byte(input logic [7:0] data);
        for (int bit_index=7; bit_index>=0; bit_index--)
            pulse(data[bit_index]);
    endtask
endinterface

module spi_receiver_tb;
    timeunit 1ns;
    timeprecision 1ps;
    spi_tb_bus bus();
    logic [7:0] rx_data;
    logic rx_valid;
    int checks=0;
    spi_slave_rx dut(.sclk(bus.sclk),.cs(bus.cs),.mosi(bus.mosi),.rx_data(rx_data),.rx_valid(rx_valid));

    task automatic check_byte(input logic [7:0] data);
        for (int bit_index=7; bit_index>=0; bit_index--) begin
            bus.pulse(data[bit_index]);
            if (rx_valid !== (bit_index==0))
                $fatal(1,"Incorrect rx_valid when receiving bit %0d of %h",bit_index,data);
            if (bit_index==0 && rx_data !== data)
                $fatal(1,"Received %h expected %h",rx_data,data);
            checks++;
        end
    endtask

    initial begin
        bus.pulse(0);
        if (rx_valid !== 0) $fatal(1,"Deselected SPI receiver reported a byte");
        bus.cs=0;
        check_byte(8'hA5);
        check_byte(8'h3C);
        repeat (3) bus.pulse(1);
        bus.cs=1;
        bus.pulse(0);
        if (rx_valid !== 0) $fatal(1,"Deselect failed to clear rx_valid");
        bus.cs=0;
        check_byte(8'h00);
        check_byte(8'hFF);
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end
endmodule

module spi_top_unit_tb;
    timeunit 1ns;
    timeprecision 1ps;
    spi_tb_bus bus();
    logic [7:0] led;
    int checks=0;
`ifdef SPI_TOP1
    spi_slave_top1 dut(.SPI_SCLK(bus.sclk),.SPI_MOSI(bus.mosi),.SPI_CS(bus.cs),.LED(led));
`elsif SPI_TOP3
    logic miso;
    spi_slave_top3 dut(.SPI_SCLK(bus.sclk),.SPI_MOSI(bus.mosi),.SPI_CS(bus.cs),.SPI_MISO(miso),.LED(led));
`else
    spi_slave_top2 dut(.SPI_SCLK(bus.sclk),.SPI_MOSI(bus.mosi),.SPI_CS(bus.cs),.LED(led));
`endif

    task automatic check_frame(input logic signed [7:0] x,y);
        logic [7:0] expected;
        logic signed [15:0] product;
        bus.cs=0;
        bus.send_byte(x);
`ifdef SPI_TOP1
        expected=x;
`else
        bus.send_byte(y);
        // The wrapper captures each valid RX byte at the subsequent rising edge.
        bus.pulse(0);
        product=x*y;
        expected=product[7:0];
`endif
        if (led !== expected)
            $fatal(1,"LED mismatch for %h,%h: got %h expected %h",x,y,led,expected);
        bus.cs=1;
        bus.pulse(0);
`ifdef SPI_TOP3
        if (miso !== 0) $fatal(1,"Deselected MISO did not reset low");
`endif
        checks++;
    endtask

    initial begin
        bus.pulse(0);
        check_frame(8'shFE,8'sh07);
        check_frame(8'sh80,8'sh80);
        check_frame(8'sh7F,8'sh02);
        check_frame(8'sh00,8'shFF);
        $display("UNIT_RESULT checks=%0d",checks);
        $finish;
    end
endmodule
