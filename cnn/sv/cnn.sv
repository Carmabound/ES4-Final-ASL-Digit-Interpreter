// Top level of the CNN: connects the memories, the two math units and the controller.
//
//   grid (32 x 24) -> conv_unit (4 filters, ReLU, pooling) -> pooled RAM (660 values)
//                  -> dense_unit (10 scores, pick highest) -> digit
//
// To use: put a grid in the grid RAM, pulse start for one clock, wait for done.
// The grid RAM must return square (row, col) from address row*32 + col,
// one clock after the address (a normal RAM read, like ramdp).
module cnn (
    input  logic       clk,
    input  logic       rst,
    input  logic       start,
    output logic [9:0] grid_addr,
    input  logic       grid_pixel,
    output logic       busy,
    output logic       done,       // one clock pulse when digit is ready
    output logic [3:0] digit       // 0-9, held until the next done
);

    // wires between the blocks
    logic [5:0]  conv_w_addr;
    logic [1:0]  conv_b_addr;
    logic [7:0]  conv_w;
    logic [15:0] conv_b;
    logic        conv_en, first_square, last_square, first_position;

    logic        pool_we;
    logic [9:0]  pool_waddr, pool_raddr;
    logic [7:0]  pool_wdata, pool_rdata;

    logic [12:0] dense_w_addr;
    logic [3:0]  dense_b_addr;
    logic [7:0]  dense_w;
    logic [31:0] dense_b;
    logic        dense_en, first_input, last_input;
    logic [3:0]  digit_index, best_digit;
    logic        finish;

    controller ctrl (
        .clk(clk), .rst(rst), .start(start),
        .grid_addr(grid_addr), .conv_w_addr(conv_w_addr), .conv_b_addr(conv_b_addr),
        .conv_en(conv_en), .first_square(first_square), .last_square(last_square),
        .first_position(first_position),
        .pool_we(pool_we), .pool_waddr(pool_waddr), .pool_raddr(pool_raddr),
        .dense_w_addr(dense_w_addr), .dense_b_addr(dense_b_addr),
        .dense_en(dense_en), .first_input(first_input), .last_input(last_input),
        .digit_index(digit_index), .busy(busy), .finish(finish)
    );

    // Weight memories (files made by export_fpga.py)
    rom #(.WORD_SIZE(8),  .N_WORDS(36),   .ADDR_WIDTH(6),  .FILE("conv_w.mem"))
        conv_w_rom  (.clk(clk), .r_addr(conv_w_addr),  .r_data(conv_w));
    rom #(.WORD_SIZE(16), .N_WORDS(4),    .ADDR_WIDTH(2),  .FILE("conv_b.mem"))
        conv_b_rom  (.clk(clk), .r_addr(conv_b_addr),  .r_data(conv_b));
    rom #(.WORD_SIZE(8),  .N_WORDS(6600), .ADDR_WIDTH(13), .FILE("dense_w.mem"))
        dense_w_rom (.clk(clk), .r_addr(dense_w_addr), .r_data(dense_w));
    rom #(.WORD_SIZE(32), .N_WORDS(10),   .ADDR_WIDTH(4),  .FILE("dense_b.mem"))
        dense_b_rom (.clk(clk), .r_addr(dense_b_addr), .r_data(dense_b));

    conv_unit conv (
        .clk(clk), .en(conv_en), .pixel(grid_pixel),
        .weight(conv_w), .bias(conv_b),
        .first_square(first_square), .last_square(last_square),
        .first_position(first_position), .pooled_value(pool_wdata)
    );

    // Pooled RAM: Anila's ramdp from the RAM prelab
    ramdp #(.WORD_SIZE(8), .N_WORDS(660), .ADDR_WIDTH(10)) pooled_ram (
        .clk(clk), .r_addr(pool_raddr), .r_data(pool_rdata),
        .w_addr(pool_waddr), .w_data(pool_wdata), .w_enable(pool_we)
    );

    dense_unit dense (
        .clk(clk), .en(dense_en), .weight(dense_w), .value(pool_rdata),
        .bias(dense_b), .first_input(first_input), .last_input(last_input),
        .digit(digit_index), .best_digit(best_digit)
    );

    // Save the answer at the end
    always @(posedge clk) begin
        if (rst) begin
            done  <= 0;
            digit <= 0;
        end else begin
            done <= finish;
            if (finish) digit <= best_digit;
        end
    end
endmodule
