// Change the cursor once per new key press.
module hid_led_cursor #(
    parameter integer LED_COUNT = 8,
    parameter integer POSITION_BITS = 3
)(
    input wire clk, rst, report,
    input wire [47:0] keys,
    output reg [POSITION_BITS-1:0] position
);
    wire [5:0] left, right, invalid;
    reg held_left, held_right;
    wire new_left = (|left) && !held_left;
    wire new_right = (|right) && !held_right;
    localparam [POSITION_BITS-1:0] LAST = LED_COUNT - 1;

    genvar i;
    generate for (i = 0; i < 6; i = i + 1) begin : slot
        wire [7:0] usage = keys[i*8 +: 8];
        assign left[i] = usage == 8'h21 || usage == 8'h5c;
        assign right[i] = usage == 8'h23 || usage == 8'h5e;
        assign invalid[i] = usage >= 1 && usage <= 3;
    end endgenerate

    always @(posedge clk) begin
        if (rst) begin
            position <= 0;
            held_left <= 0;
            held_right <= 0;
        end else if (report && !(|invalid)) begin
            held_left <= |left;
            held_right <= |right;
            case ({new_left, new_right})
                2'b10: position <= position == 0 ? LAST : position - 1'b1;
                2'b01: position <= position == LAST ? 0 : position + 1'b1;
                default: ;
            endcase
        end
    end
endmodule
