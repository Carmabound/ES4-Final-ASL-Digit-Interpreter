// ASL digit reader: SD card -> grid RAM -> CNN -> answer on the LEDs
//
// LEDs while running (each image is shown for 6 seconds, then the next one loads):
//   green  on          = an answer is being shown
//   blue   blinks N    = the CNN's answer is N (1-9)
//   blue   one long 2 s blink = the answer is 0
//   red    on          = a grid file was missing or the wrong size (check the SD card)

module top (
    output logic SD_MOSI,
    output logic SD_SCK,
    output logic SD_CS,
    input  logic SD_MISO,

    output logic led_red,
    output logic led_green,
    output logic led_blue
);

// 12 MHz clock (from Lab 6, ES4)
logic clk;
SB_HFOSC #(.CLKHF_DIV("0b10")) osc (.CLKHFPU(1'b1), .CLKHFEN(1'b1), .CLKHF(clk));

// startup reset
logic [15:0] reset_count = 16'd0;
logic rstn = 1'b0;
always @(posedge clk)
    if (!rstn) begin
        if (reset_count == 16'hFFFF) rstn <= 1'b1;
        else reset_count <= reset_count + 1'b1;
    end

// SD card reader (loops over files, one request at a time)
logic [1:0] card_type, filesystem_type;
logic [3:0] card_stat;
logic [2:0] filesystem_stat;
logic       start, ready, file_done, file_found, outen;
logic [7:0] outbyte, file_index, name_len;
logic [127:0] name;

sd_spi_file_reader #(.MAX_NAME_LEN(16), .SPI_CLK_DIV(16)) sd_reader (
    .rstn(rstn), .clk(clk),
    .start(start), .file_name_in(name), .file_name_len(name_len),
    .ready(ready), .file_done(file_done),
    .spi_ssn(SD_CS), .spi_sck(SD_SCK), .spi_mosi(SD_MOSI), .spi_miso(SD_MISO),
    .card_type(card_type), .card_stat(card_stat),
    .filesystem_type(filesystem_type), .filesystem_stat(filesystem_stat),
    .file_found(file_found), .outen(outen), .outbyte(outbyte));

// grid loader + CNN
logic [3:0] digit;
logic       digit_valid, showing, error;
logic [7:0] phase;

asl_core core (
    .clk(clk), .rstn(rstn),
    .start(start), .file_index(file_index), .name(name), .name_len(name_len),
    .ready(ready), .file_done(file_done), .file_found(file_found),
    .outen(outen), .outbyte(outbyte),
    .digit(digit), .digit_valid(digit_valid), .showing(showing),
    .phase(phase), .error(error));

// show the answer on the LEDs (phase = 0.25 s steps)
logic blue_on;
always_comb begin
    if (!showing || error)  blue_on = 1'b0;
    else if (digit == 4'd0) blue_on = (phase >= 8'd2) && (phase < 8'd10);              // one long blink
    else                    blue_on = (phase >= 8'd2) && (phase < 8'd2 + 2 * digit) && !phase[0];
end

assign led_red   = ~error;
assign led_green = ~(showing && !error);
assign led_blue  = ~blue_on;

endmodule
