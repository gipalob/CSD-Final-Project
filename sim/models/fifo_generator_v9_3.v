// Behavioural stand-in for the Core Generator FIFO: independent clocks,
// first-word fall-through, 32 x 512, asynchronous reset. Pointers cross clock
// domains through two registers, so empty/full lag as they do on hardware.
`timescale 1ns / 1ps
module fifo_generator_v9_3 (
    input rst, input wr_clk, input rd_clk,
    input [31:0] din, input wr_en, input rd_en,
    output [31:0] dout, output full, output empty
);
    reg [31:0] mem [0:511];
    reg [9:0] wp = 0, rp = 0, wp_1 = 0, wp_2 = 0, rp_1 = 0, rp_2 = 0;

    assign empty = (rp == wp_2);
    assign full  = ((wp - rp_2) & 10'h3FF) == 10'd512;
    assign dout  = mem[rp[8:0]];

    always @(posedge wr_clk or posedge rst)
        if (rst) begin wp <= 0; rp_1 <= 0; rp_2 <= 0; end
        else begin
            rp_1 <= rp; rp_2 <= rp_1;
            if (wr_en && !full) begin mem[wp[8:0]] <= din; wp <= wp + 1'b1; end
        end

    always @(posedge rd_clk or posedge rst)
        if (rst) begin rp <= 0; wp_1 <= 0; wp_2 <= 0; end
        else begin
            wp_1 <= wp; wp_2 <= wp_1;
            if (rd_en && !empty) rp <= rp + 1'b1;
        end
endmodule
