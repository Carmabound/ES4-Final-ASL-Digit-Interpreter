//from left to right:
// CS, MOSI, MISO, SCK, GND, VCC(?), SDA, SCL

module top (
    output logic SD_MOSI,
    output logic SD_SCK,
    output logic SD_CS,
    input logic SD_MISO,

    output logic led_red,
    output logic led_green,
    output logic led_blue
);

//Produces a 12MHz clock signal on the CLKHF output (from Lab 6, ES4)

logic clk;

SB_HFOSC #(
    .CLKHF_DIV("0b10")
) osc (
    .CLKHFPU(1'b1), // Power up
    .CLKHFEN(1'b1), // Enable
    .CLKHF(clk) // Clock output
);

//startup reset

logic [15:0] reset_count = 16'd0; //16 bit counter
logic rstn = 1'b0; //reset signal

always @(posedge clk) begin
    if (!rstn) begin //if rest is false, it will trigger reset when the count reaches 16'hFFFF, or it keeps counting until it does.
        if (reset_count == 16'hFFFF) begin
        rstn <= 1'b1;
        end else begin
            reset_count <= reset_count + 1'b1;
        end 
    end
end

//card reader status signals

logic [1:0] card_type; //what is its type?
logic [3:0] card_stat; //what's the status?
logic [1:0] filesystem_type; //what type of file?
logic [2:0] filesystem_stat; //what's the file's satus?

logic file_found; //was the file in the card found?
logic outen; //is a new byte availible?
logic [7:0] outbyte; //contains the data byte

//instantiate the SD card reader

sd_spi_file_reader #(
    .FILE_NAME_LEN(10),
    .FILE_NAME("frames.bin"),
    .SPI_CLK_DIV(16)
) 
sd_reader(
    .rstn(rstn),
    .clk(clk),

    .spi_ssn(SD_CS),
    .spi_sck(SD_SCK),
    .spi_mosi(SD_MOSI),
    .spi_miso(SD_MISO),

    .card_type(card_type),
    .card_stat(card_stat),
    .filesystem_type(filesystem_type),
    .filesystem_stat(filesystem_stat),

    .file_found(file_found),
    .outen(outen),
    .outbyte(outbyte)
);

logic card_ok = 0, boot_ok = 0;

always_ff @(posedge clk) begin
    if (card_stat == 4'd8 || card_stat == 4'd9) card_ok <= 1;  // card initialized (IDLE/READING)
    if (filesystem_type >= 2'd2)                boot_ok <= 1;  // FAT16/FAT32 recognized
end

assign led_red   = ~card_ok;      // card initialized
assign led_green = ~boot_ok;      // FAT filesystem found
assign led_blue  = ~file_found;   // frames.bin found

endmodule