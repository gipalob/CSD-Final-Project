module i2c_av_config (
    input clk,
    input reset,
    input [6:0] binAudioLevel, //7-bit audio level from top.v - an input to the audio codec to be loaded into codec's regs

    output i2c_sclk,
    inout  i2c_sdat,

    output [3:0] status
);

reg [23:0] i2c_data;
reg [15:0] lut_data;
reg [3:0]  lut_index = 4'd0;

parameter LAST_INDEX = 4'ha;

reg  i2c_start = 1'b0;
wire i2c_done;
wire i2c_ack;

i2c_controller control (
    .clk (clk),
    .i2c_sclk (i2c_sclk),
    .i2c_sdat (i2c_sdat),
    .i2c_data (i2c_data),
    .start (i2c_start),
    .done (i2c_done),
    .ack (i2c_ack)
);

// binAudioLevel comes from the 100 MHz domain and changes only on a button press
reg [6:0] level_meta, level_sync, level_sent;
reg       volume_update = 1'b0;   // rewriting just the two output-volume registers
always @(posedge clk) {level_sync, level_meta} <= {level_meta, binAudioLevel};

always @(*) begin
    case (lut_index)
        // 7 bit addr, 9 bit data
        4'h0: lut_data <= 16'h0c10; // power on everything except out
        4'h1: lut_data <= 16'h0017; // left input   - addr: 0000000 data: 000010111, volume 010111  (0db)
        4'h2: lut_data <= 16'h0217; // right input  - addr: 0000001 data: 000010111, volume 010111  (0db)
        4'h3: lut_data <= {9'b000001000, level_sent}; // left output, og below: modified to have audio vol ctrl
        4'h4: lut_data <= {9'b000001100, level_sent}; // right output, og below: modified to have audio vol ctrl
        // 4'h3: lut_data <= 16'h0479; // left output  - addr: 0000010 data: 001111001, volume 1111001 (0db)
        // 4'h4: lut_data <= 16'h0679; // right output - addr: 0000011 data: 001111001, volume 1111001 (0db)
        4'h5: lut_data <= 16'h08d4; // analog path
        4'h6: lut_data <= 16'h0a04; // digital path
        4'h7: lut_data <= 16'h0e01; // digital IF
        4'h8: lut_data <= 16'h1020; // sampling rate
        4'h9: lut_data <= 16'h0c00; // power on everything
        4'ha: lut_data <= 16'h1201; // activate
        default: lut_data <= 16'h0000;
    endcase
end

reg [1:0] control_state = 2'b00;

assign status = lut_index;

always @(posedge clk) begin
    if (reset) begin
        lut_index <= 4'd0;
        i2c_start <= 1'b0;
        control_state <= 2'b00;
        volume_update <= 1'b0;
        level_sent <= binAudioLevel;
    end else begin
        case (control_state)
            2'b00: begin
                i2c_start <= 1'b1;
                i2c_data <= {8'h34, lut_data};
                control_state <= 2'b01;
            end
            2'b01: begin
                i2c_start <= 1'b0;
                control_state <= 2'b10;
            end
            2'b10: if (i2c_done) begin
                if (i2c_ack) begin
                    if (lut_index == LAST_INDEX || (volume_update && lut_index == 4'h4))
                        control_state <= 2'b11;
                    else begin
                        lut_index <= lut_index + 1'b1;
                        control_state <= 2'b00;
                    end
                end else
                    control_state <= 2'b00;
            end
            2'b11: if (level_sync != level_sent) begin   // volume changed after start-up
                level_sent <= level_sync;
                volume_update <= 1'b1;
                lut_index <= 4'h3;
                control_state <= 2'b00;
            end
        endcase
    end
end

endmodule
