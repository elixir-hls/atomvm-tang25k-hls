`timescale 1ns/1ps

module panel_cycle_tb;
    reg clk = 0, rst = 1;
    wire [5:0] generated, reference;
    wire touch_cs_n;

    virtual_led_panel dut (
        .clk(clk), .rst(rst), .led_valid(1'b0), .led_levels(8'b0),
        .sclk(generated[0]), .mosi(generated[1]), .idle(generated[2]),
        .lcd_cs_n(generated[3]), .lcd_dc(generated[4]), .lcd_rst_n(generated[5]), .touch_cs_n(touch_cs_n)
    );

    virtual_led_panel_reference #(
        .TICKS_PER_MS(1), .SPI_HALF_PERIOD(1), .SPI_GAP(32),
        .ART_WORDS(`ART_WORDS), .OFF_START(`OFF_START), .ON_START(`ON_START)
    ) baseline (
        .clk(clk), .rst(rst), .pause(1'b0), .led_levels(8'b0),
        .sclk(reference[0]), .mosi(reference[1]), .idle(reference[2]),
        .lcd_cs_n(reference[3]), .lcd_dc(reference[4]), .lcd_rst_n(reference[5])
    );

    task tick;
        #5; clk = 1;
        #1;
        if (touch_cs_n !== 1'b1) $fatal(1, "touch selected in a grid-only panel");
        if (generated !== reference)
            $fatal(1, "panel signals differ at %0t: EHLS=%b RTL=%b",
                   $time, generated, reference);
        #4; clk = 0;
    endtask

    initial begin
        repeat (3) tick;
        rst = 0;
        repeat (16000) tick;
        rst = 1;
        tick;
        rst = 0;
        repeat (16000) tick;
        $display("PASS: panel initialization, first RGB565 pixels and mid-frame reset match cycle for cycle");
        $finish;
    end
endmodule
