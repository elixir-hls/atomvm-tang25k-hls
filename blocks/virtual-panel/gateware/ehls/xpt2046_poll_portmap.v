module xpt2046_poll(
    input wire clk, rst, grant, miso,
    output wire request, cs_n, sclk, mosi, sample_valid, down,
    output wire [11:0] raw_x, raw_y
);

    ehls_xpt2046_poll circuit (
        .sys_clk(clk), .sys_rst(rst), .command({miso, grant}),
        .pins({raw_y, raw_x, down, sample_valid, mosi, sclk, cs_n, request})
    );
endmodule
