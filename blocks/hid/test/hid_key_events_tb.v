`timescale 1ns/1ps
module hid_key_events_tb;
    reg clk = 0, rst = 1, report = 0, ready = 1;
    reg [47:0] keys = 0;
    reg [7:0] modifiers = 0;
    wire valid;
    wire [8:0] event_word;
    reg [8:0] expected [0:5];
    integer received = 0;

    always #5 clk = ~clk;
    hid_key_events dut (clk, rst, report, keys, modifiers, valid, ready, event_word);

    always @(posedge clk) begin
        if (valid && ready) begin
            if (received >= 6 || event_word !== expected[received])
                $fatal(1, "Unexpected event %h at index %0d", event_word, received);
            received = received + 1;
        end
    end

    task send_report(input [47:0] new_keys, input [7:0] new_modifiers);
        begin
            @(negedge clk);
            keys = new_keys;
            modifiers = new_modifiers;
            report = 1;
            @(negedge clk);
            report = 0;
        end
    endtask

    task expect_count(input integer count);
        begin
            repeat (48) @(negedge clk);
            if (received != count)
                $fatal(1, "Expected %0d events, got %0d", count, received);
        end
    endtask

    initial begin
        expected[0] = 9'h162;
        expected[1] = 9'h127;
        expected[2] = 9'h1e1;
        expected[3] = 9'h062;
        expected[4] = 9'h027;
        expected[5] = 9'h0e1;
        repeat (3) @(negedge clk);
        rst = 0;

        ready = 0;
        send_report(48'h0000622762, 8'h02);
        expect_count(0);
        if (!valid || event_word !== 9'h162)
            $fatal(1, "Event did not stay available under backpressure");
        ready = 1;
        expect_count(3);

        send_report(48'h0000006227, 8'h02); // reorder and drop duplicate
        expect_count(3);
        send_report(48'h010101010101, 8'h02); // rollover preserves held keys
        expect_count(3);
        send_report(48'h0000000027, 8'h02);
        expect_count(4);
        send_report(0, 0); // all keys released
        expect_count(6);
        $display("PASS HID key events");
        $finish;
    end
endmodule
