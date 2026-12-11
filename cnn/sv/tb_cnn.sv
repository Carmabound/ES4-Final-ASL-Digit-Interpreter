// ============================================================================
// tb_cnn.sv : tests cnn.sv against the Python golden model.
//
// For each of the 50 test grids exported by export_fpga.py:
//   - acts as the grid RAM (answers grid_addr one clock later, like ramdp.sv)
//   - pulses start, waits for done
//   - checks digit against test_labels.mem
// For the first 5 grids it also checks all 660 pooled values against
// test_pooled.mem, so a bug in the filter/pooling stage is easy to find.
//
// Goal: "PASSED 50 / 50". Any mismatch is a bug, because Python did the
// exact same whole-number math.
//
// Run (Icarus Verilog), from the folder holding the .mem and .svh files:
//   iverilog -g2012 -o tb_cnn.vvp tb_cnn.sv cnn.sv
//   vvp tb_cnn.vvp
// ============================================================================
`timescale 1ns/1ps

module tb_cnn;

    `include "cnn_params.svh"   // N_TESTS, N_POOLED, ...

    localparam int GRID_BITS   = GRID_H * GRID_W;   // 768
    localparam int N_POOL_REFS = 5;

    logic clk = 0;
    logic rst = 1;
    logic start = 0;
    logic [9:0] grid_addr;
    logic       grid_pixel;
    logic       busy, done;
    logic [3:0] digit;

    always #5 clk = ~clk;   // 100 MHz in simulation (speed doesn't matter here)

    cnn dut (
        .clk(clk), .rst(rst), .start(start),
        .grid_addr(grid_addr), .grid_pixel(grid_pixel),
        .busy(busy), .done(done), .digit(digit)
    );

    // Test data from Python
    logic       test_grids  [0:N_TESTS*GRID_BITS-1];   // test*768 + row*32 + col
    logic [3:0] test_labels [0:N_TESTS-1];
    logic [7:0] test_pooled [0:N_POOL_REFS*N_POOLED-1];

    initial begin
        $readmemb("test_grids.mem",  test_grids);
        $readmemh("test_labels.mem", test_labels);
        $readmemh("test_pooled.mem", test_pooled);
    end

    // Pretend to be the grid RAM: answer one clock after the address
    integer t;   // which test grid is loaded
    always_ff @(posedge clk)
        grid_pixel <= test_grids[t*GRID_BITS + grid_addr[9:5]*GRID_W + grid_addr[4:0]];

    integer passed = 0, pool_errors, cycles, k;

    initial begin
        t = 0;
        repeat (3) @(posedge clk);
        rst = 0;

        for (t = 0; t < N_TESTS; t = t + 1) begin
            // start pulse (one clock)
            @(posedge clk); start <= 1;
            @(posedge clk); start <= 0;

            // wait for done, with a timeout
            cycles = 0;
            while (!done && cycles < 200000) begin
                @(posedge clk); cycles = cycles + 1;
            end
            if (!done) begin
                $display("TIMEOUT on test %0d", t);
                $finish;
            end

            // check the filter + pooling stage for the first few grids
            if (t < N_POOL_REFS) begin
                pool_errors = 0;
                for (k = 0; k < N_POOLED; k = k + 1)
                    if (dut.pooled_ram[k] !== test_pooled[t*N_POOLED + k]) begin
                        if (pool_errors < 5)
                            $display("  test %0d: pooled[%0d] = %0d, Python says %0d",
                                     t, k, dut.pooled_ram[k], test_pooled[t*N_POOLED + k]);
                        pool_errors = pool_errors + 1;
                    end
                $display("test %2d: pooled values %s (%0d mismatches)", t,
                         pool_errors == 0 ? "MATCH" : "DIFFER", pool_errors);
            end

            // check the answer
            if (digit === test_labels[t]) passed = passed + 1;
            else $display("test %2d: FAIL  cnn says %0d, Python says %0d", t, digit, test_labels[t]);
        end

        $display("----------------------------------------");
        $display("PASSED %0d / %0d   (%0d clocks per grid)", passed, N_TESTS, cycles);
        $display("----------------------------------------");
        $finish;
    end

endmodule
