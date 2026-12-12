// Testbench: runs the 50 test grids from Python through cnn
// and checks each answer against test_labels.mem.
`timescale 1ns/1ps

module tb_cnn;
    logic clk = 0;
    logic rst = 1;
    logic start = 0;
    logic [9:0] grid_addr;
    logic grid_pixel;
    logic busy, done;
    logic [3:0] digit;

    cnn dut (
        .clk(clk), .rst(rst), .start(start),
        .grid_addr(grid_addr), .grid_pixel(grid_pixel),
        .busy(busy), .done(done), .digit(digit)
    );

    always #5 clk = ~clk;

    // 50 test grids (768 bits each) and the right answers, made by export_fpga.py
    logic       grids  [0:50*768-1];
    logic [3:0] labels [0:49];
    initial begin
        $readmemb("test_grids.mem", grids);
        $readmemh("test_labels.mem", labels);
    end

    // Acts like the grid RAM: returns the square one clock after the address
    integer t = 0;
    always @(posedge clk) begin
        grid_pixel <= grids[t*768 + grid_addr];
    end

    integer passed = 0;
    initial begin
        #20 rst = 0;
        for (t = 0; t < 50; t = t + 1) begin
            @(posedge clk) start = 1;
            @(posedge clk) start = 0;
            @(posedge done);
            #1;
            if (digit == labels[t]) passed = passed + 1;
            else $display("Grid %0d: cnn says %0d, Python says %0d", t, digit, labels[t]);
        end
        $display("PASSED %0d / 50", passed);
        $finish;
    end
endmodule
