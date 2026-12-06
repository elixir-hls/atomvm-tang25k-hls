// Mode 0, 16-bit commands or 32-bit pixel pairs, MSB first. DC and chip select are managed by the caller.
module lcd_spi_word #(
    parameter integer HALF_PERIOD = 2
)(
    input wire clk, rst, start,
    input wire pair,
    input wire [31:0] word,
    output reg busy, sclk, mosi
);
    reg [31:0] shift;
    reg [4:0] remaining;
    integer divider;

    always @(posedge clk) begin
        if (rst) begin
            busy <= 0;
            sclk <= 0;
            mosi <= 0;
            divider <= 0;
            shift <= 0;
            remaining <= 0;
        end else if (!busy) begin
            if (start) begin
                busy <= 1;
                shift <= pair ? word : {word[15:0], 16'b0};
                mosi <= pair ? word[31] : word[15];
                remaining <= pair ? 31 : 15;
                divider <= HALF_PERIOD - 1;
            end
        end else if (divider != 0) begin
            divider <= divider - 1;
        end else begin
            divider <= HALF_PERIOD - 1;
            sclk <= ~sclk;
            if (sclk) begin
                if (remaining == 0)
                    busy <= 0;
                else begin
                    remaining <= remaining - 1'b1;
                    shift <= {shift[30:0], 1'b0};
                    mosi <= shift[30];
                end
            end
        end
    end
endmodule
