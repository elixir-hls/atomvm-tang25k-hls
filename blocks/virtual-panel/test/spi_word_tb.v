module spi_word_tb;
    parameter integer HALF_PERIOD = 2;

    reg clk = 0, rst = 1, start = 0, pair = 0;
    reg [31:0] word = 0;
    wire busy, sclk, mosi;
    wire [2:0] pins;

    lcd_spi_word_reference #(.HALF_PERIOD(HALF_PERIOD)) reference (
        .clk(clk), .rst(rst), .start(start), .pair(pair), .word(word),
        .busy(busy), .sclk(sclk), .mosi(mosi)
    );
    lcd_spi_word generated (
        .clk(clk), .rst(rst), .start(start), .pair(pair), .word(word),
        .busy(pins[0]), .sclk(pins[1]), .mosi(pins[2])
    );

    task tick;
        #5; clk = 1;
        #1;
        if (pins !== {mosi, sclk, busy})
            $fatal(1, "SPI differs at %0t: got %b expected %b", $time, pins, {mosi, sclk, busy});
        #4; clk = 0;
    endtask

    task send(input wide, input [31:0] data);
        pair = wide;
        word = data;
        start = 1;
        tick;
        start = 0;
        repeat (64 * HALF_PERIOD + 1) tick;
    endtask

    initial begin
        tick;
        rst = 0;
        send(0, 32'hdead_85a6);
        send(1, 32'ha635_586c);
        pair = 1;
        start = 1;
        tick;
        start = 0;
        repeat (5) tick;
        rst = 1;
        tick;
        rst = 0;
        send(0, 32'hffff_0001);
        $display("LCD SPI equivalent at HALF_PERIOD=%0d", HALF_PERIOD);
        $finish;
    end
endmodule
