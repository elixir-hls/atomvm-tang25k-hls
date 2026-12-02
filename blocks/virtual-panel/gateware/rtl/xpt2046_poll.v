// Read Z1, X, Y and power down the ADC. The caller grants an idle LCD bus.
module xpt2046_poll #(
    parameter integer HALF_PERIOD = 17,
    parameter integer INTERVAL = 250000
)(
    input wire clk, rst, grant, miso,
    output wire request,
    output reg cs_n, sclk, mosi,
    output reg sample_valid, down,
    output reg [11:0] raw_x, raw_y
);
    localparam integer COUNT_BITS = $clog2(INTERVAL + 1);
    localparam integer DIV_BITS = $clog2(HALF_PERIOD + 1);
    reg [COUNT_BITS-1:0] poll;
    reg [DIV_BITS-1:0] divider;
    reg [1:0] command_index;
    reg [4:0] bit_index;
    reg [23:0] tx, rx;
    reg pressure;

    assign request = poll == 0 || !cs_n;

    function [23:0] command;
        input [1:0] index;
        begin
            case (index)
                0: command = 24'hb10000; // Z1
                1: command = 24'hd10000; // X
                2: command = 24'h910000; // Y
                3: command = 24'h900000; // PD = 00
            endcase
        end
    endfunction

    wire [23:0] following = command(command_index + 2'd1);

    always @(posedge clk) begin
        sample_valid <= 0;
        if (rst) begin
            cs_n <= 1;
            sclk <= 0;
            mosi <= 0;
            poll <= 0;
            down <= 0;
            raw_x <= 0;
            raw_y <= 0;
        end else begin
            if (poll != 0)
                poll <= poll - 1'b1;

            if (cs_n) begin
                if (grant && poll == 0) begin
                    poll <= INTERVAL - 1;
                    divider <= HALF_PERIOD - 1;
                    cs_n <= 0;
                    command_index <= 0;
                    bit_index <= 0;
                    tx <= command(0);
                    mosi <= 1;
                    rx <= 0;
                end
            end else if (divider != 0) begin
                divider <= divider - 1'b1;
            end else begin
                divider <= HALF_PERIOD - 1;
                sclk <= !sclk;
                if (!sclk) begin
                    rx <= {rx[22:0], miso};
                end else if (bit_index != 23) begin
                    bit_index <= bit_index + 1'b1;
                    tx <= {tx[22:0], 1'b0};
                    mosi <= tx[22];
                end else begin
                    case (command_index)
                        0: pressure <= rx[14:3] >= 80;
                        1: raw_x <= rx[14:3];
                        2: raw_y <= rx[14:3];
                        3: begin
                            cs_n <= 1;
                            mosi <= 0;
                            down <= pressure;
                            sample_valid <= 1;
                        end
                    endcase
                    if (command_index != 3) begin
                        command_index <= command_index + 1'b1;
                        bit_index <= 0;
                        tx <= following;
                        mosi <= following[23];
                        rx <= 0;
                    end
                end
            end
        end
    end
endmodule
