`timescale 1ns/1ps

module touch_tb;
    reg clk = 0;
    always #5 clk = ~clk;

    reg rst = 1, grant = 0;
    reg [11:0] pressure = 120, x = 150, y = 150;
    wire cs_n, sclk, mosi, request, sample_valid, down;
    wire [11:0] raw_x, raw_y;
    wire [1:0] levels;

    integer bits = 0;
    reg [7:0] received;
    reg [23:0] response;
    reg [7:0] expected;
    wire miso = response[23 - bits % 24];

    always @* begin
        case (bits / 24)
            0: begin expected = 8'hb1; response = {9'b0, pressure, 3'b0}; end
            1: begin expected = 8'hd1; response = {9'b0, x, 3'b0}; end
            2: begin expected = 8'h91; response = {9'b0, y, 3'b0}; end
            default: begin expected = 8'h90; response = 0; end
        endcase
    end

    always @(negedge cs_n) bits = 0;
    always @(posedge sclk) begin
        if (cs_n || !request) $fatal(1, "SPI clock outside a reserved transfer");
        received = {received[6:0], mosi};
        if (bits % 24 == 7 && received !== expected)
            $fatal(1, "incorrect XPT2046 command %h, expected %h", received, expected);
        bits = bits + 1;
    end

    xpt2046_poll poll (
        .clk(clk), .rst(rst), .grant(grant), .miso(miso), .request(request),
        .cs_n(cs_n), .sclk(sclk), .mosi(mosi), .sample_valid(sample_valid),
        .down(down), .raw_x(raw_x), .raw_y(raw_y)
    );

    touch_switches #(
        .COUNT(2), .SLIDES(2'b10), .X_MIN({12'd300, 12'd100}), .X_MAX({12'd400, 12'd200}),
        .Y_MIN({12'd100, 12'd100}), .Y_MAX({12'd200, 12'd200})
    ) switches (
        .clk(clk), .rst(rst), .sample_valid(sample_valid), .down(down),
        .raw_x(raw_x), .raw_y(raw_y), .levels(levels)
    );

    task expect_level(input [1:0] value);
        begin
            repeat (3) @(posedge sample_valid);
            @(negedge clk);
            if (bits != 96 || raw_x !== x || raw_y !== y)
                $fatal(1, "Incorrect ADC transaction or returned coordinates");
            @(negedge clk);
            if (levels !== value) $fatal(1, "switch levels %b, expected %b", levels, value);
            // Update the simulated ADC before the next transaction.
            wait (cs_n);
        end
    endtask

    task expect_samples(input integer count, input [1:0] value);
        repeat (count) begin
            @(posedge sample_valid);
            repeat (2) @(negedge clk);
            if (levels !== value)
                $fatal(1, "switch changed during continued touch: %b, expected %b", levels, value);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        repeat (10) @(negedge clk);
        if (!request || !cs_n) $fatal(1, "touch must wait for an idle LCD");
        grant = 1;
        expect_level(2'b01);
        pressure = 0;
        expect_samples(2, 2'b01);
        pressure = 120;
        expect_samples(2, 2'b01);
        x = 250;
        expect_samples(2, 2'b01);
        x = 150;
        expect_samples(3, 2'b01);
        x = 250;
        expect_level(2'b00);
        x = 150;
        expect_level(2'b01);
        pressure = 0;
        expect_level(2'b00);
        x = 350;
        pressure = 100;
        expect_level(2'b10);
        pressure = 0;
        expect_samples(2, 2'b10);
        pressure = 100;
        expect_level(2'b10);
        pressure = 0;
        expect_level(2'b10);
        pressure = 100;
        expect_level(2'b00);
        $display("PASS: XPT2046 commands, bus grant, push and slide behavior");
        $finish;
    end

    initial #300000 $fatal(1, "timeout");
endmodule
