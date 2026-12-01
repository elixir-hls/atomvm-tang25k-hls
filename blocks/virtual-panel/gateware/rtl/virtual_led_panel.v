// ILI9486, 480 x 320, 16-bit command/argument transfers and RGB565 pixels.
module virtual_led_panel #(
    parameter integer TICKS_PER_MS = 50000,
    parameter integer SPI_HALF_PERIOD = 2,
    parameter integer SPI_GAP = 32,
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
    output reg lcd_cs_n, lcd_dc, lcd_rst_n
);
    localparam RESET_WAIT = 0, WAKE_WAIT = 1, INIT = 2, INIT_WAIT = 3,
               SETUP = 4, WINDOW = 5, ROM_WAIT = 6, RUN = 7, PIXEL = 8,
               PIXEL_DONE = 9, IDLE = 10, START_SPI = 11, WAIT_SPI = 12, SPI_GAP_WAIT = 13, RESET_START = 14;
    localparam integer ADDR_BITS = ART_WORDS > 1 ? $clog2(ART_WORDS) : 1;
    localparam integer DELAY_BITS = $clog2(150 * TICKS_PER_MS + 1);
    reg [3:0] state, after_spi;
    reg [DELAY_BITS-1:0] delay_count;
    reg [6:0] init_index;
    reg [3:0] window_index;
    reg background, booting, turn_on;
    reg [LED_COUNT-1:0] drawn;
    localparam [POSITION_BITS-1:0] LAST_LED = LED_COUNT - 1;
    reg [POSITION_BITS-1:0] boot_slot;
    reg [POSITION_BITS-1:0] window_led, scan_led;
    wire [POSITION_BITS-1:0] next_led = scan_led == LAST_LED ? 0 : scan_led + 1'b1;
    wire [8:0] x_start = LED_X[9 * window_led +: 9];
    wire [8:0] x_end = x_start + WIDTHS[6 * window_led +: 6] - 1'b1;
    wire [8:0] y_start = LED_Y[9 * window_led +: 9];
    wire [8:0] y_end = y_start + HEIGHTS[6 * window_led +: 6] - 1'b1;
    wire [POSITION_BITS-1:0] slot = booting ? boot_slot : scan_led;
    wire [11:0] slot_pixels = WIDTHS[6 * slot +: 6] * HEIGHTS[6 * slot +: 6];
    wire slot_on = !booting && led_levels[scan_led];
    wire [2:0] sprite = {STYLES[2 * slot +: 2], slot_on};
    assign idle = state == IDLE;
    reg [17:0] pixels_left;
    reg [ADDR_BITS-1:0] art_addr;
    reg [31:0] art_run;
    reg [15:0] run_left, color;
    reg [31:0] art [0:ART_WORDS-1];
    initial $readmemh(ART_FILE, art);
    always @(posedge clk)
        art_run <= art[art_addr];

    localparam integer GAP_BITS = $clog2(SPI_GAP + 1);
    reg [GAP_BITS-1:0] gap_count;
    reg start_spi, spi_pair, first_pending;
    reg [15:0] first_pixel;
    reg [31:0] spi_word;
    wire busy;
    lcd_spi_word #(.HALF_PERIOD(SPI_HALF_PERIOD)) spi (
        .clk(clk), .rst(rst), .start(start_spi), .pair(spi_pair), .word(spi_word),
        .busy(busy), .sclk(sclk), .mosi(mosi)
    );

    reg [9:0] init_entry;
    always @* begin
        case (init_index)
`include "lcd_panel_init.vh"
            default: init_entry = {2'd3, 8'b0};
        endcase
    end

    reg [7:0] window_byte;
    always @* begin
        case (window_index)
            0: window_byte = 8'h2a;
            1: window_byte = background ? 0 : {7'b0, x_start[8]};
            2: window_byte = background ? 0 : x_start[7:0];
            3: window_byte = background ? 1 : {7'b0, x_end[8]};
            4: window_byte = background ? 223 : x_end[7:0];
            5: window_byte = 8'h2b;
            6: window_byte = background ? 0 : {7'b0, y_start[8]};
            7: window_byte = background ? 0 : y_start[7:0];
            8: window_byte = background ? 1 : {7'b0, y_end[8]};
            9: window_byte = background ? 63 : y_end[7:0];
            default: window_byte = 8'h2c;
        endcase
    end

    task send_word;
        input dc;
        input pair;
        input [31:0] data;
        input [3:0] resume_state;
        begin
            lcd_dc <= dc;
            spi_word <= data;
            spi_pair <= pair;
            gap_count <= SPI_GAP - 1;
            after_spi <= resume_state;
            state <= SPI_GAP_WAIT;
        end
    endtask

    always @(posedge clk) begin
        start_spi <= 0;
        if (rst) begin
            state <= RESET_START;
            init_index <= 0;
            window_index <= 0;
            background <= 1;
            booting <= 1;
            boot_slot <= 0;
            drawn <= 0;
            scan_led <= 0;
            lcd_cs_n <= 1;
            lcd_rst_n <= 1;
            lcd_dc <= 0;
            art_addr <= 0;
        end else begin
            case (state)
                RESET_START: begin
                    lcd_rst_n <= 0;
                    delay_count <= 50 * TICKS_PER_MS - 1;
                    state <= RESET_WAIT;
                end
                RESET_WAIT: if (delay_count == 0) begin
                    lcd_rst_n <= 1;
                    delay_count <= 150 * TICKS_PER_MS - 1;
                    state <= WAKE_WAIT;
                end else delay_count <= delay_count - 1'b1;
                WAKE_WAIT: if (delay_count == 0) begin
                    state <= INIT;
                end else delay_count <= delay_count - 1'b1;
                INIT: begin
                    init_index <= init_index + 1'b1;
                    case (init_entry[9:8])
                        0, 1: send_word(init_entry[8], 1'b0, {24'b0, init_entry[7:0]}, INIT);
                        2: begin
                            delay_count <= 150 * TICKS_PER_MS - 1;
                            state <= INIT_WAIT;
                        end
                        3: begin
                            lcd_cs_n <= 1;
                            state <= SETUP;
                        end
                    endcase
                end
                INIT_WAIT: if (delay_count == 0)
                    state <= INIT;
                else delay_count <= delay_count - 1'b1;
                SETUP: begin
                    window_index <= 0;
                    first_pending <= 0;
                    pixels_left <= background ? 18'd153600 : {6'd0, slot_pixels};
                    window_led <= slot;
                    turn_on <= slot_on;
                    art_addr <= background ? 0 : SPRITES[16 * sprite +: 16];
                    if (!booting)
                        scan_led <= next_led;
                    state <= WINDOW;
                end
                WINDOW: begin
                    window_index <= window_index + 1'b1;
                    send_word(window_index != 0 && window_index != 5 && window_index != 10,
                              1'b0, {24'b0, window_byte}, window_index == 10 ? RUN : WINDOW);
                end
                ROM_WAIT: state <= RUN;
                RUN: begin
                    run_left <= art_run[31:16];
                    color <= art_run[15:0];
                    state <= PIXEL;
                end
                // Both windows have an even pixel count. Match the FM LCD
                // driver: two RGB565 pixels in one uninterrupted SPI transfer.
                PIXEL: begin
                    first_pending <= ~first_pending;
                    if (first_pending)
                        send_word(1'b1, 1'b1, {first_pixel, color}, PIXEL_DONE);
                    else begin
                        first_pixel <= color;
                        state <= PIXEL_DONE;
                    end
                end
                PIXEL_DONE: if (pixels_left == 1) begin
                    lcd_cs_n <= 1;
                    if (background) begin
                        background <= 0;
                        state <= SETUP;
                    end else if (booting) begin
                        if (boot_slot == LAST_LED) begin
                            booting <= 0;
                            state <= IDLE;
                        end else begin
                            boot_slot <= boot_slot + 1'b1;
                            state <= SETUP;
                        end
                    end else begin
                        drawn[window_led] <= turn_on;
                        state <= IDLE;
                    end
                end else begin
                    pixels_left <= pixels_left - 1'b1;
                    if (run_left == 0) begin
                        art_addr <= art_addr + 1'b1;
                        state <= ROM_WAIT;
                    end else begin
                        run_left <= run_left - 1'b1;
                        state <= PIXEL;
                    end
                end
                IDLE: if (!pause) begin
                    if (led_levels[scan_led] != drawn[scan_led])
                        state <= SETUP;
                    else
                        scan_led <= next_led;
                end
                SPI_GAP_WAIT: if (gap_count == 0) begin
                    lcd_cs_n <= 0;
                    start_spi <= 1;
                    state <= START_SPI;
                end else gap_count <= gap_count - 1'b1;
                START_SPI: state <= WAIT_SPI;
                WAIT_SPI: if (!busy) begin
                    // The LCD adapter needs a CS boundary for each command
                    // and argument. Keep CS low across the pixel stream.
                    if (!spi_pair)
                        lcd_cs_n <= 1;
                    state <= after_spi;
                end
                default: state <= RESET_WAIT;
            endcase
        end
    end
endmodule
