// Apply the configured hit boxes, and expose the push or slide level for each part.
module touch_switches #(
    parameter integer COUNT = 1,
    parameter [COUNT-1:0] SLIDES = 0,
    parameter [12*COUNT-1:0] X_MIN = 0, X_MAX = 0, Y_MIN = 0, Y_MAX = 0
)(
    input wire clk, rst, sample_valid, down,
    input wire [11:0] raw_x, raw_y,
    output wire [COUNT-1:0] levels
);
    wire [COUNT-1:0] hit;
    wire [31:0] hit_word = hit;
    wire [31:0] pushes, slides;

    for (genvar i = 0; i < COUNT; i = i + 1) begin : part
        assign hit[i] = raw_x >= X_MIN[12*i +: 12] && raw_x <= X_MAX[12*i +: 12] &&
                        raw_y >= Y_MIN[12*i +: 12] && raw_y <= Y_MAX[12*i +: 12];
    end
    assign levels = (pushes[COUNT-1:0] & ~SLIDES) | (slides[COUNT-1:0] & SLIDES);

    ehls_touch_switches circuit (
        .sys_clk(clk), .sys_rst(rst), .command({hit_word, down, sample_valid}),
        .pins({slides, pushes})
    );
endmodule
