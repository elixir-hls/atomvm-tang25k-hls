// Connect the panel's existing SPI ports to the EHLS-generated controller.
module lcd_spi_word(
    input wire clk, rst, start, pair,
    input wire [31:0] word,
    output wire busy, sclk, mosi
);
    ehls_spi_word circuit (
        .sys_clk(clk), .sys_rst(rst), .command({word, pair, start}),
        .pins({mosi, sclk, busy})
    );
endmodule
