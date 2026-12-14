// asl_core: everything after the SD card reader.
//   1. asks the reader for grid_0.bin, grid_1.bin, ... one at a time (loops forever)
//   2. writes the 768 bytes of each file into the grid RAM (byte k = square k)
//   3. runs the CNN on the grid
//   4. shows the answer for SHOW_TICKS x 0.25 s, then moves to the next file
module asl_core #(
    parameter int TICK = 3_000_000,   // clocks per 0.25 s at 12 MHz (smaller in simulation)
    parameter int SHOW_TICKS = 24     // 6 s per image
)(
    input  logic        clk,
    input  logic        rstn,
    // to / from sd_spi_file_reader
    output logic        start,
    output logic [7:0]  file_index,
    output logic [127:0] name,        // file name for the reader (from grid_list.svh)
    output logic [7:0]  name_len,
    input  logic        ready,
    input  logic        file_done,
    input  logic        file_found,
    input  logic        outen,
    input  logic [7:0]  outbyte,
    // results
    output logic [3:0]  digit,        // last answer from the CNN
    output logic        digit_valid,  // 1 once the first answer is in
    output logic        showing,      // 1 while an answer is being shown
    output logic [7:0]  phase,        // 0.25 s steps since the answer came in
    output logic        error         // a file was missing or shorter than 768 bytes
);
    `include "grid_list.svh"   // NUM_FILES and the file names (made by make_grids.py)

    typedef enum logic [2:0] {S_REQ, S_LOAD, S_RUN, S_WAIT, S_SHOW} state_t;
    state_t state = S_REQ;

    logic [9:0]  wr_addr = 0;
    logic        cnn_start, cnn_done, cnn_busy;
    logic [3:0]  cnn_digit;
    logic [9:0]  grid_addr;
    logic        grid_pixel;
    logic [23:0] tick = 0;

    initial begin file_index = 0; digit = 0; digit_valid = 0; error = 0; phase = 0; end

    assign start     = (state == S_REQ) && ready;
    assign cnn_start = (state == S_RUN);
    assign showing   = (state == S_SHOW);

    always_ff @(posedge clk) begin
        if (!rstn) begin
            state <= S_REQ; file_index <= 0; wr_addr <= 0;
        end else case (state)
            S_REQ:  if (ready) begin wr_addr <= 0; state <= S_LOAD; end
            S_LOAD: begin
                if (outen && wr_addr != 10'd768) wr_addr <= wr_addr + 1'b1;
                if (file_done) begin
                    if (file_found && wr_addr == 10'd768) state <= S_RUN;
                    else begin error <= 1; state <= S_SHOW; tick <= 0; phase <= 0; end
                end
            end
            S_RUN:  state <= S_WAIT;                       // one-clock start pulse
            S_WAIT: if (cnn_done) begin
                        digit <= cnn_digit; digit_valid <= 1;
                        tick <= 0; phase <= 0; state <= S_SHOW;
                    end
            S_SHOW: if (tick == TICK - 1) begin
                        tick <= 0;
                        if (phase == SHOW_TICKS - 1) begin
                            file_index <= (file_index == NUM_FILES - 1) ? 8'd0 : file_index + 1'b1;
                            state <= S_REQ;
                        end else phase <= phase + 1'b1;
                    end else tick <= tick + 1'b1;
            default: state <= S_REQ;
        endcase
    end

    // grid RAM: written from the SD card, read by the CNN (data 1 clock after address)
    ramdp #(.WORD_SIZE(1), .N_WORDS(1024), .ADDR_WIDTH(10)) grid_ram (
        .clk(clk), .r_addr(grid_addr), .r_data(grid_pixel),
        .w_addr(wr_addr), .w_data(outbyte[0]),
        .w_enable(state == S_LOAD && outen && wr_addr != 10'd768));

    cnn the_cnn (
        .clk(clk), .rst(!rstn), .start(cnn_start),
        .grid_addr(grid_addr), .grid_pixel(grid_pixel),
        .busy(cnn_busy), .done(cnn_done), .digit(cnn_digit));
endmodule
