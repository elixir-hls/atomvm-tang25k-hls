// Convert one touch contact into stable GPIO levels.
module touch_switches #(
    parameter integer COUNT = 1,
    parameter [COUNT-1:0] SLIDES = 0,
    parameter [12*COUNT-1:0] X_MIN = 0, X_MAX = 0, Y_MIN = 0, Y_MAX = 0
)(
    input wire clk, rst, sample_valid, down,
    input wire [11:0] raw_x, raw_y,
    output wire [COUNT-1:0] levels
);
    reg [COUNT-1:0] pushes, slides, previous_hit;
    reg previous_down, older_down, held;
    reg [COUNT-1:0] previous_push_hit, older_push_hit;
    wire [COUNT-1:0] hit;
    wire [COUNT-1:0] push_hit = down ? hit & ~SLIDES : 0;
    assign levels = pushes | slides;

    genvar i;
    generate for (i = 0; i < COUNT; i = i + 1) begin : part
        assign hit[i] = raw_x >= X_MIN[12*i +: 12] && raw_x <= X_MAX[12*i +: 12] &&
                        raw_y >= Y_MIN[12*i +: 12] && raw_y <= Y_MAX[12*i +: 12];
    end endgenerate

    always @(posedge clk) begin
        if (rst) begin
            pushes <= 0;
            slides <= 0;
            previous_hit <= 0;
            previous_down <= 0;
            older_down <= 0;
            previous_push_hit <= 0;
            older_push_hit <= 0;
            held <= 0;
        end else if (sample_valid) begin
            previous_hit <= hit;
            previous_down <= down;
            older_down <= previous_down;
            previous_push_hit <= push_hit;
            older_push_hit <= previous_push_hit;

            // Two hits assert a push; three misses release it.
            pushes <= (push_hit & previous_push_hit) |
                      (pushes & (push_hit | previous_push_hit | older_push_hit));

            if (!held && down && previous_down && hit == previous_hit) begin
                held <= 1;
                slides <= slides ^ (hit & SLIDES);
            end else if (!down && !previous_down && !older_down) begin
                // A momentary pressure dropout does not re-arm the toggle.
                held <= 0;
            end
        end
    end
endmodule
