// ILI9486, 480 x 320, 16-bit command/argument transfers and RGB565 pixels.
module virtual_led_panel #(
    parameter ART_FILE = "panel_art.mem",
    parameter integer ART_WORDS = 1,
    parameter integer OFF_START = 0,
    parameter integer ON_START = 0,
    parameter integer LED_COUNT = 8,
    parameter integer POSITION_BITS = 3,
    parameter [9*LED_COUNT-1:0] LED_X = {9'd412, 9'd356, 9'd300, 9'd244, 9'd188, 9'd132, 9'd76, 9'd20},
    parameter [9*LED_COUNT-1:0] LED_Y = {8{9'd136}},
    parameter [6*LED_COUNT-1:0] WIDTHS = {LED_COUNT{6'd48}},
    parameter [6*LED_COUNT-1:0] HEIGHTS = {LED_COUNT{6'd48}},
    parameter [2*LED_COUNT-1:0] STYLES = 0,
    parameter [127:0] SPRITES = {96'd0, ON_START[15:0], OFF_START[15:0]}
)(
    input wire clk, rst, pause,
    input wire [LED_COUNT-1:0] led_levels,
    output wire sclk, mosi, idle,
    output wire lcd_cs_n, lcd_dc, lcd_rst_n
);
    localparam INIT = 2, SETUP = 4, WINDOW = 5, RUN = 7, IDLE = 10;
    localparam integer ADDR_BITS = ART_WORDS > 1 ? $clog2(ART_WORDS) : 1;
    localparam [7:0] LAST_LED = LED_COUNT - 1;

    wire [3:0] state, window_index;
    wire [6:0] init_index;
    wire background, booting, turn_on, start_spi, spi_pair, busy, mark_drawn;
    wire [7:0] boot_slot, window_led, scan_led;
    wire [31:0] art_addr, spi_word;
    wire [7:0] slot = booting ? boot_slot : scan_led;
    wire [8:0] x_start = LED_X[9 * window_led +: 9];
    wire [8:0] x_end = x_start + WIDTHS[6 * window_led +: 6] - 1'b1;
    wire [8:0] y_start = LED_Y[9 * window_led +: 9];
    wire [8:0] y_end = y_start + HEIGHTS[6 * window_led +: 6] - 1'b1;
    wire [11:0] slot_pixels = WIDTHS[6 * slot +: 6] * HEIGHTS[6 * slot +: 6];
    wire slot_on = !booting && led_levels[scan_led];
    wire [2:0] sprite = {STYLES[2 * slot +: 2], slot_on};
    wire [15:0] sprite_start = SPRITES[16 * sprite +: 16];

    reg [31:0] art [0:ART_WORDS-1];
    reg [31:0] art_run;
    initial $readmemh(ART_FILE, art);
    always @(posedge clk)
        art_run <= art[art_addr[ADDR_BITS-1:0]];

    // The EHLS step emits a write request at draw completion. Forward it
    // during the following IDLE scan, including when there is only one part.
    reg [LED_COUNT-1:0] drawn;
    always @(posedge clk)
        if (rst)
            drawn <= 0;
        else if (mark_drawn)
            drawn[window_led] <= turn_on;

    wire displayed = mark_drawn && window_led == scan_led ? turn_on : drawn[scan_led];
    assign idle = state == IDLE;

    lcd_spi_word spi (
        .clk(clk), .rst(rst), .start(start_spi), .pair(spi_pair), .word(spi_word),
        .busy(busy), .sclk(sclk), .mosi(mosi)
    );

    function [9:0] init_lookup;
        input [6:0] init_index;
        reg [9:0] init_entry;
        begin
            case (init_index)
`include "lcd_panel_init.vh"
                default: init_entry = {2'd3, 8'b0};
            endcase
            init_lookup = init_entry;
        end
    endfunction
    wire [9:0] init_entry = init_lookup(init_index);

    reg [35:0] payload;
    always @* begin
        case (state)
            INIT: payload = {26'b0, init_entry};
            SETUP: payload = {8'b0, sprite_start, slot_pixels};
            WINDOW: payload = {y_end, y_start, x_end, x_start};
            RUN: payload = {4'b0, art_run};
            default: payload = 0;
        endcase
    end

    ehls_virtual_led_panel circuit (
        .sys_clk(clk), .sys_rst(rst),
        .command({payload, (scan_led == LAST_LED), (boot_slot == LAST_LED),
                  (led_levels[scan_led] != displayed), slot_on, pause, busy}),
        .pins({mark_drawn, lcd_rst_n, lcd_dc, lcd_cs_n, spi_word, spi_pair, start_spi,
               art_addr, scan_led, window_led, boot_slot, turn_on, booting, background,
               window_index, init_index, state})
    );
endmodule
