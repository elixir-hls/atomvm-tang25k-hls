`timescale 1ns/1ps

module part_windows_tb;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1;
    reg [2:0] levels = 0;
    wire sclk, mosi, cs_n, dc, lcd_rst_n;

    // Each synthetic sprite is a single run with a distinct color.
    virtual_led_panel #(
        .TICKS_PER_MS(1), .SPI_HALF_PERIOD(1), .SPI_GAP(1),
        .LED_COUNT(3), .POSITION_BITS(2), .ART_FILE("test_parts.mem"), .ART_WORDS(12),
        .LED_X({9'd300, 9'd100, 9'd211}), .LED_Y({9'd190, 9'd190, 9'd60}),
        .WIDTHS({6'd48, 6'd48, 6'd24}), .HEIGHTS({6'd48, 6'd48, 6'd4}),
        .STYLES({2'd2, 2'd1, 2'd3}),
        .SPRITES({16'd10, 16'd9, 16'd8, 16'd7, 16'd6, 16'd5, 16'd4, 16'd3})
    ) panel (
        .clk(clk), .rst(rst), .pause(1'b0), .led_levels(levels), .sclk(sclk),
        .mosi(mosi), .lcd_cs_n(cs_n), .lcd_dc(dc), .lcd_rst_n(lcd_rst_n)
    );

    integer packet = 0, word_index = 0, bits = 0;
    reg [15:0] word;
    reg [7:0] expected [0:10];
    integer x0, y0, x1, y1, pixels, color;

    always @(negedge cs_n) begin
        case (packet)
            1: begin x0=0; y0=0; x1=479; y1=319; color=0; end
            2, 5: begin x0=211; y0=60; x1=234; y1=63; color=packet == 2 ? 9 : 10; end
            3, 6: begin x0=100; y0=190; x1=147; y1=237; color=packet == 3 ? 5 : 6; end
            default: begin x0=300; y0=190; x1=347; y1=237; color=packet == 4 ? 7 : 8; end
        endcase
        pixels = (x1-x0+1)*(y1-y0+1);
        expected[0] = 'h2a;
        expected[1] = x0 >> 8;
        expected[2] = x0;
        expected[3] = x1 >> 8;
        expected[4] = x1;
        expected[5] = 'h2b;
        expected[6] = y0 >> 8;
        expected[7] = y0;
        expected[8] = y1 >> 8;
        expected[9] = y1;
        expected[10] = 'h2c;
    end

    always @(posedge sclk) begin
        if (cs_n || !lcd_rst_n) $fatal(1, "SPI outside LCD transaction");
        word = {word[14:0], mosi};
        bits = bits + 1;
        if (bits == 16) begin
            if (packet != 0) begin
                if (word_index < 11) begin
                    if (word !== {8'b0, expected[word_index]})
                        $fatal(1, "incorrect window for packet %0d word %0d", packet, word_index);
                end else if (!dc || word !== color[15:0]) begin
                    $fatal(1, "incorrect sprite for packet %0d", packet);
                end
            end
            word_index = word_index + 1;
            bits = 0;
        end
    end

    always @(posedge cs_n) if (!rst) begin
        if (bits) $fatal(1, "partial SPI word");
        if (word_index == (packet == 0 ? 62 : 11 + pixels)) begin
            packet = packet + 1;
            word_index = 0;
        end else if (packet != 0 && word_index > 11) begin
            $fatal(1, "incorrect pixel count for packet %0d", packet);
        end
    end

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        wait (packet == 5);
        @(negedge clk) levels = 3'b111;
        wait (packet == 8);
        $display("PASS: variable part windows, pixel counts and sprite selection");
        $finish;
    end

    initial #100000000 $fatal(1, "timeout");
endmodule
