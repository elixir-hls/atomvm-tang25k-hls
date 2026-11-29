module hid_rom #(
    parameter INIT_FILE = "usb_hid_host_rom.mem"
) (
    input wire clk, en,
    input wire [9:0] addr,
    output reg [3:0] data
);
    reg [3:0] mem [0:1023];
    initial $readmemh(INIT_FILE, mem);

    always @(posedge clk)
        if (en)
            data <= mem[addr];
endmodule
