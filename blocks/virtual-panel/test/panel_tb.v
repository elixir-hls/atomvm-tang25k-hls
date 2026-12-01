`timescale 1ns/1ps

module panel_tb;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1;
    reg [`LED_COUNT-1:0] led_levels = 1;
    wire sclk, mosi, cs_n, dc, lcd_rst_n;
    localparam LAST = `LED_COUNT - 1;
    virtual_led_panel #(
        .TICKS_PER_MS(1), .SPI_HALF_PERIOD(1), .ART_FILE("panel_art.mem"),
        .LED_COUNT(`LED_COUNT), .LED_X(`LED_X), .LED_Y(`LED_Y),
        .ART_WORDS(`ART_WORDS), .OFF_START(`OFF_START), .ON_START(`ON_START)
    ) dut (
        .clk(clk), .rst(rst), .pause(1'b0), .led_levels(led_levels),
        .sclk(sclk), .mosi(mosi), .lcd_cs_n(cs_n), .lcd_dc(dc), .lcd_rst_n(lcd_rst_n)
    );

    reg [31:0] art [0:`ART_WORDS-1];
    initial $readmemh("panel_art.mem", art);
    integer packet = 0, index = 0, bits = 0, run_addr = 0, remaining = 0;
    reg [15:0] received;
    time last_sclk;
    reg [7:0] expected_window [0:10];

    integer x0, x1, y0, y1;
    integer boot_slot = 0;
    wire loading_off = packet == 2 && boot_slot < `LED_COUNT;
    localparam [9*`LED_COUNT-1:0] X_COORDS = `LED_X, Y_COORDS = `LED_Y;
    always @(negedge cs_n) begin
        bits = 0;
        remaining = 0;
        case (packet)
            1: run_addr = 0;
            4, 5, 7: run_addr = `OFF_START;
            default: run_addr = `ON_START;
        endcase
        case (packet)
            3, 5: x0 = LAST == 7 ? 412 : 272;
            6, 7: x0 = LAST == 7 ? 76 : 216;
            default: x0 = LAST == 7 ? 20 : 160;
        endcase
        y0 = LAST == 7 ? 136 : (packet == 3 || packet == 5 ? 164 : 108);
        if (loading_off) begin
            x0 = X_COORDS[9 * boot_slot +: 9];
            y0 = Y_COORDS[9 * boot_slot +: 9];
            run_addr = `OFF_START;
        end
        x1 = x0 + 47;
        y1 = y0 + 47;
        expected_window[0] = 'h2a;
        expected_window[1] = packet == 1 ? 0 : x0 >> 8;
        expected_window[2] = packet == 1 ? 0 : x0 & 255;
        expected_window[3] = packet == 1 ? 1 : x1 >> 8;
        expected_window[4] = packet == 1 ? 223 : x1 & 255;
        expected_window[5] = 'h2b;
        expected_window[6] = packet == 1 ? 0 : y0 >> 8;
        expected_window[7] = packet == 1 ? 0 : y0 & 255;
        expected_window[8] = packet == 1 ? 1 : y1 >> 8;
        expected_window[9] = packet == 1 ? 63 : y1 & 255;
        expected_window[10] = 'h2c;
    end

    always @(posedge sclk) begin
        if (cs_n || !lcd_rst_n) $fatal(1, "SPI clock outside selected, active panel");
        if (packet > 0 && index >= 12 && (index % 2 == 0) && bits == 0 &&
            $time - last_sclk != 20)
            $fatal(1, "gap within a pixel pair");
        last_sclk = $time;
        received = {received[14:0], mosi};
        bits = bits + 1;
        if (bits == 16) begin
            if (packet == 0) begin
                if (index == 0 && (dc || received !== 16'h01)) $fatal(1, "software reset");
                if (index == 1 && (dc || received !== 16'h11)) $fatal(1, "sleep out");
                if (index == 2 && (dc || received !== 16'h3a)) $fatal(1, "pixel format command");
                if (index == 3 && (!dc || received !== 16'h55)) $fatal(1, "RGB565 format");
                if (index == 61 && (dc || received !== 16'h29)) $fatal(1, "display on");
            end else if (index < 11) begin
                if (received !== {8'b0, expected_window[index]} ||
                    dc !== (index != 0 && index != 5 && index != 10))
                    $fatal(1, "window %0d word %0d: %h DC=%b", packet, index, received, dc);
            end else begin
                if (!remaining) remaining = int'(art[run_addr][31:16]) + 1;
                if (!dc || received !== art[run_addr][15:0])
                    $fatal(1, "pixel mismatch at window %0d word %0d", packet, index);
                remaining = remaining - 1;
                if (!remaining) run_addr = run_addr + 1;
            end
            bits = 0;
            index = index + 1;
        end
    end

    always @(posedge cs_n) if (!rst) begin
        if (bits) $fatal(1, "partial SPI word");
        if (index == (packet == 0 ? 62 : packet == 1 ? 153611 : 2315)) begin
            if (loading_off)
                boot_slot = boot_slot + 1;
            else
                packet = packet + 1;
            index = 0;
        end else if (packet != 0 && index > 11) begin
            $fatal(1, "early end of pixel stream at word %0d", index);
        end
    end

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        wait (packet == 3);
        // LED zero stays lit while the last LED is turned on.
        @(negedge clk) led_levels[LAST] = 1;
        wait (packet == 3 && index > 11);
        // Change a different level while the last LED is being drawn.
        @(negedge clk) led_levels[0] = 0;
        wait (packet == 5);
        @(negedge clk) led_levels = 0;
        wait (packet == 6);
        @(negedge clk) led_levels[1] = 1;
        wait (packet == 7);
        @(negedge clk) led_levels = 0;
        wait (packet == 8);
        repeat (100) @(negedge clk);
        if (!cs_n || packet != 8) $fatal(1, "unexpected extra update");
        $display("PASS: SPI framing, independent LED levels, and all LEDs off");
        $finish;
    end

    initial #150000000 $fatal(1, "timeout");
endmodule
