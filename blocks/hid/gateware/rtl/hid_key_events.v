// Convert Boot Keyboard reports into a set difference, including modifiers.
module hid_key_events (
    input wire clk, rst, report,
    input wire [47:0] keys,
    input wire [7:0] modifiers,
    output wire valid,
    input wire ready,
    output reg [8:0] event_word
);
    reg [47:0] previous_keys, next_keys;
    reg [7:0] previous_modifiers, next_modifiers;
    reg [4:0] index;
    reg evaluate, event_valid;

    wire press = index < 6;
    wire [2:0] slot = press ? index[2:0] : index[2:0] - 3'd6;
    wire [2:0] modifier = index[2:0] - 3'd4; // indices 12..19
    wire [47:0] current = press ? next_keys : previous_keys;
    wire [47:0] other = press ? previous_keys : next_keys;
    wire [7:0] usage = current[slot * 8 +: 8];
    wire [5:0] already_present;
    wire [5:0] earlier_duplicate;
    wire [5:0] invalid_report;
    genvar i;
    generate for (i = 0; i < 6; i = i + 1) begin : compare_slot
        assign already_present[i] = other[i*8 +: 8] == usage;
        assign earlier_duplicate[i] = i < slot && current[i*8 +: 8] == usage;
        assign invalid_report[i] = (keys[i*8 +: 8] != 0 && keys[i*8 +: 8] <= 3);
    end endgenerate

    // Register the comparison before driving the async FIFO write controls.
    assign valid = event_valid && !rst;

    always @(posedge clk) begin
        if (rst) begin
            previous_keys <= 0;
            next_keys <= 0;
            previous_modifiers <= 0;
            next_modifiers <= 0;
            index <= 20;
            evaluate <= 1;
            event_valid <= 0;
            event_word <= 0;
        end else if (index == 20) begin
            if (report) begin
                previous_keys <= next_keys;
                previous_modifiers <= next_modifiers;
                if (!(|invalid_report))
                    next_keys <= keys;
                next_modifiers <= modifiers;
                index <= 0;
            end
        end else if (evaluate) begin
            evaluate <= 0;
            if (index < 12) begin
                event_valid <= usage > 3 && !(|already_present) && !(|earlier_duplicate);
                event_word <= {press, usage};
            end else begin
                event_valid <= previous_modifiers[modifier] != next_modifiers[modifier];
                event_word <= {next_modifiers[modifier], 5'b11100, modifier};
            end
        end else if (!event_valid || ready) begin
            index <= index + 1'b1;
            evaluate <= 1;
            event_valid <= 0;
        end
    end
endmodule
