`timescale 1ns/1ps

module part_windows_tb;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1;
    reg [7:0] digit = 0;
    reg lamp = 0;
    wire sclk, mosi, cs_n, dc, lcd_rst_n, touch_cs_n;
    integer touch_transactions = 0;

    always @(negedge touch_cs_n) if (!rst) begin
        if (!cs_n) $fatal(1, "touch selected during an LCD transaction");
        touch_transactions = touch_transactions + 1;
    end

    virtual_led_panel panel (
        .clk(clk), .rst(rst), .digit(digit), .lamp(lamp), .sclk(sclk),
        .mosi(mosi), .lcd_cs_n(cs_n), .lcd_dc(dc), .lcd_rst_n(lcd_rst_n),
        .touch_cs_n(touch_cs_n), .miso(1'b0)
    );

    integer packet = 0, word_index = 0, bits = 0;
    reg [15:0] word;
    reg [7:0] expected [0:10];
    integer x0, y0, x1, y1, pixels, slot, run_addr, remaining;
    reg [31:0] art [0:`ART_WORDS-1];
    reg [35:0] windows [0:9];

    initial begin
        $readmemh("panel_art.mem", art);
        $readmemh("part_windows.mem", windows);
    end

    always @(negedge cs_n) begin
        if (!rst && !touch_cs_n) $fatal(1, "LCD selected during a touch transaction");
        remaining = 0;
        if (packet == 1) begin
            x0 = 0; y0 = 0; x1 = 479; y1 = 319; run_addr = 0;
        end else if (packet > 1) begin
            case (packet)
                12: slot = 0;
                13: slot = 7;
                14: slot = 8;
                default: slot = packet - 2;
            endcase
            x0 = windows[slot][8:0];
            x1 = windows[slot][17:9];
            y0 = windows[slot][26:18];
            y1 = windows[slot][35:27];
            if (slot == 9)
                run_addr = `PUSH_OFF;
            else if (slot == 8)
                run_addr = packet >= 12 ? `LED_ON : `LED_OFF;
            else
                run_addr = packet >= 12 ? `DIGIT_ON : `DIGIT_OFF;
        end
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

    always @(posedge sclk) if (touch_cs_n) begin
        if (cs_n || !lcd_rst_n) $fatal(1, "SPI outside LCD transaction");
        word = {word[14:0], mosi};
        bits = bits + 1;
        if (bits == 16) begin
            if (packet != 0) begin
                if (word_index < 11) begin
                    if (word !== {8'b0, expected[word_index]})
                        $fatal(1, "incorrect window for packet %0d word %0d", packet, word_index);
                end else begin
                    if (!remaining) remaining = int'(art[run_addr][31:16]) + 1;
                    if (!dc || word !== art[run_addr][15:0])
                        $fatal(1, "incorrect sprite for packet %0d word %0d", packet, word_index);
                    remaining = remaining - 1;
                    if (!remaining) run_addr = run_addr + 1;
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
        wait (packet == 12);
        @(negedge clk);
        digit = 8'h81;
        lamp = 1;
        wait (packet == 15);
        if (touch_transactions == 0) $fatal(1, "touch never received an SPI grant");
        $display("PASS: named part windows, sprites and shared SPI arbitration");
        $finish;
    end

    initial #150000000 $fatal(1, "timeout");
endmodule
