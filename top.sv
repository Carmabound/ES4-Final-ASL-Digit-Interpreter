module main(
    input logic clock,
    output logic [5:0] rgb_gen,
    output logic hsync,
    output logic vsync,
    output logic test
);

logic [9:0] col_gen;
logic [9:0] row_gen;
logic screen_clock;
logic valid;

assign screen_clock = test;

mypll u_mypll_1(
    .clock_in(clock),
    .clock_out(test)
);

pattern_gen u_pattern_gen_1(
    .col(col_gen),
    .row(row_gen),
    .valid(valid),
    .clk(screen_clock),
    .rgb(rgb_gen)
);

vga u_vga_1(
    .clk(screen_clock),
    .row(row_gen),
    .col(col_gen),
    .hsync(hsync),
    .vsync(vsync),
    .valid(valid)
);


endmodule