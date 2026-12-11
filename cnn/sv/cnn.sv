// ============================================================================
// cnn.sv : tiny CNN that reads a 32 x 24 black-and-white grid and outputs the
//          ASL digit (0-9). Same math, same order, as the Python golden model
//          in export_fpga.py.
//
//   grid (32 x 24 bits)
//     -> 4 filters (3x3) + ReLU + 2x2 max pooling  -> 660 values (8-bit)
//     -> dense layer                               -> 10 scores
//     -> highest score                             -> digit
//
// How to use it:
//   1. Put a grid in the grid RAM (Reagan's module).
//   2. Pulse `start` high for one clock.
//   3. Wait for `done` (one clock pulse). `digit` then holds the answer
//      until the next `done`.
//
// Grid RAM interface: this module drives grid_addr = {row[4:0], col[4:0]}
// (= row*32 + col). The grid RAM must return that square's bit on grid_pixel
// ONE clock later (a normal synchronous RAM read, like ramdp.sv).
//
// Every step takes 2 clocks: one to send an address, one to use the data
// (memories answer one clock after the address). About 61,000 clocks per
// grid: 5 ms at 12 MHz.
// ============================================================================
module cnn #(
    parameter CONV_W_FILE  = "conv_w.mem",
    parameter CONV_B_FILE  = "conv_b.mem",
    parameter DENSE_W_FILE = "dense_w.mem",
    parameter DENSE_B_FILE = "dense_b.mem"
) (
    input  logic       clk,
    input  logic       rst,         // active-high reset
    input  logic       start,       // pulse: a new grid is ready
    output logic [9:0] grid_addr,   // {row, col} of the square we want
    input  logic       grid_pixel,  // that square's bit, one clock later
    output logic       busy,        // high while computing
    output logic       done,        // one-clock pulse: digit is ready
    output logic [3:0] digit        // the answer, 0-9
);

    `include "cnn_params.svh"   // N_FILTERS, SHIFT, POOL_H, POOL_W, N_POOLED, N_CLASSES

    localparam int N_DENSE_W = N_CLASSES * N_POOLED;   // 6600

    // ------------------------------------------------------------------------
    // Weights (loaded from the .mem files made by export_fpga.py)
    // ------------------------------------------------------------------------
    logic signed [7:0]  conv_w  [0:N_FILTERS*9-1];   // index f*9 + kr*3 + kc
    logic signed [15:0] conv_b  [0:N_FILTERS-1];
    logic signed [7:0]  dense_w [0:N_DENSE_W-1];     // index digit*660 + i
    logic signed [31:0] dense_b [0:N_CLASSES-1];

    initial begin
        $readmemh(CONV_W_FILE,  conv_w);
        $readmemh(CONV_B_FILE,  conv_b);
        $readmemh(DENSE_W_FILE, dense_w);
        $readmemh(DENSE_B_FILE, dense_b);
    end

    // ------------------------------------------------------------------------
    // Pooled RAM: the 660 values between the two stages.
    // Address = (pool_row*15 + pool_col)*4 + filter  (same order as Keras)
    // ------------------------------------------------------------------------
    logic [7:0] pooled_ram [0:N_POOLED-1];
    logic [9:0] pool_waddr, pool_raddr;
    logic [7:0] pool_wdata, pool_rdata;
    logic       pool_we;

    always_ff @(posedge clk) begin
        if (pool_we) pooled_ram[pool_waddr] <= pool_wdata;
        pool_rdata <= pooled_ram[pool_raddr];      // 1-clock read
    end

    // Dense weight ROM (the big one, 6600 x 8 bits): 1-clock read
    logic [12:0]       dw_addr;
    logic signed [7:0] dw_data;
    always_ff @(posedge clk) dw_data <= dense_w[dw_addr];

    // ------------------------------------------------------------------------
    // Controller
    // ------------------------------------------------------------------------
    typedef enum logic [2:0] {IDLE, C_ADDR, C_ACC, C_WRITE, D_ADDR, D_ACC, FINISH} state_t;
    state_t state;

    // Filter-stage loop counters
    logic [1:0] f;          // filter       0..3
    logic [3:0] pr;         // pooled row   0..10
    logic [3:0] pc;         // pooled col   0..14
    logic       dr, dc;     // position inside the 2x2 pooling block
    logic [1:0] kr, kc;     // position inside the 3x3 filter

    // Dense-stage loop counters
    logic [3:0] d;          // digit        0..9
    logic [9:0] i;          // pooled index 0..659

    // Arithmetic
    logic signed [15:0] conv_acc;    // running total for one filter position
    logic signed [15:0] pool_best;   // biggest of the 4 positions (starts at 0 = ReLU)
    logic signed [31:0] dense_acc;   // running total for one digit
    logic signed [31:0] best_score;
    logic [3:0]         best_digit;

    // Which grid square the filter is on right now
    logic [4:0] row, col;
    assign row       = {pr, 1'b0} + dr + kr;     // 2*pr + dr + kr
    assign col       = {pc, 1'b0} + dc + kc;     // 2*pc + dc + kc
    assign grid_addr = {row, col};               // row*32 + col

    // Current filter weight
    logic signed [7:0] cw;
    assign cw = conv_w[f*9 + kr*3 + kc];

    // conv_acc after adding this square (used on the last square of a position)
    logic signed [15:0] conv_sum;
    assign conv_sum = conv_acc + (grid_pixel ? cw : 8'sd0);

    // Biggest of the 4 positions, including the one finishing now
    logic signed [15:0] pool_max;
    assign pool_max = (conv_sum > pool_best) ? conv_sum : pool_best;

    // Pooled value to store: shift right, cap at 255
    logic signed [15:0] pool_shifted;
    assign pool_shifted = pool_best >>> SHIFT;
    assign pool_wdata   = (pool_shifted > 16'sd255) ? 8'd255 : pool_shifted[7:0];
    assign pool_waddr   = (pr * POOL_W + pc) * N_FILTERS + f;
    assign pool_we      = (state == C_WRITE);

    assign pool_raddr = i;

    // Dense multiply: signed weight x unsigned pooled value
    logic signed [16:0] product;
    assign product = dw_data * $signed({1'b0, pool_rdata});

    logic signed [31:0] dense_sum;
    assign dense_sum = dense_acc + product;

    assign busy = (state != IDLE);

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done  <= 1'b0;
            digit <= 4'd0;
        end else begin
            done <= 1'b0;

            case (state)
            // ---------------------------------------------------------------
            IDLE: if (start) begin
                f <= 0; pr <= 0; pc <= 0; dr <= 0; dc <= 0; kr <= 0; kc <= 0;
                pool_best <= 0;
                state <= C_ADDR;
            end

            // --------------------- FILTER + POOLING STAGE -------------------
            // Clock 1: grid_addr shows the square; start the total at the bias
            C_ADDR: begin
                if (kr == 0 && kc == 0) conv_acc <= conv_b[f];
                state <= C_ACC;
            end

            // Clock 2: grid_pixel has arrived; add the weight if it's a 1
            C_ACC: begin
                conv_acc <= conv_sum;
                state    <= C_ADDR;
                if (kc != 2) begin
                    kc <= kc + 1'b1;
                end else if (kr != 2) begin
                    kc <= 0; kr <= kr + 1'b1;
                end else begin
                    // finished all 9 squares of this position
                    kc <= 0; kr <= 0;
                    pool_best <= pool_max;
                    if (dc == 0)      dc <= 1;
                    else if (dr == 0) begin dc <= 0; dr <= 1; end
                    else begin
                        dc <= 0; dr <= 0;
                        state <= C_WRITE;     // all 4 positions done
                    end
                end
            end

            // Store the pooled value, then move to the next pooled position
            C_WRITE: begin
                pool_best <= 0;
                state     <= C_ADDR;
                if (pc != POOL_W - 1) begin
                    pc <= pc + 1'b1;
                end else if (pr != POOL_H - 1) begin
                    pc <= 0; pr <= pr + 1'b1;
                end else if (f != N_FILTERS - 1) begin
                    pc <= 0; pr <= 0; f <= f + 1'b1;
                end else begin
                    // filter stage finished: set up the dense stage
                    d <= 0; i <= 0; dw_addr <= 0;
                    dense_acc  <= dense_b[0];
                    best_score <= 32'sh8000_0000;   // most negative number
                    best_digit <= 0;
                    state <= D_ADDR;
                end
            end

            // -------------------------- DENSE STAGE -------------------------
            // Clock 1: pool_raddr = i and dw_addr are being read
            D_ADDR: state <= D_ACC;

            // Clock 2: both values have arrived; multiply and add
            D_ACC: begin
                dw_addr <= dw_addr + 1'b1;     // weights are in order digit*660 + i
                state   <= D_ADDR;
                if (i != N_POOLED - 1) begin
                    dense_acc <= dense_sum;
                    i <= i + 1'b1;
                end else begin
                    // finished this digit's score: is it the best so far?
                    if (d == 0 || dense_sum > best_score) begin
                        best_score <= dense_sum;
                        best_digit <= d;
                    end
                    i <= 0;
                    if (d != N_CLASSES - 1) begin
                        d <= d + 1'b1;
                        dense_acc <= dense_b[d + 1'b1];
                    end else begin
                        state <= FINISH;
                    end
                end
            end

            // ----------------------------- DONE -----------------------------
            FINISH: begin
                digit <= best_digit;
                done  <= 1'b1;
                state <= IDLE;
            end

            default: state <= IDLE;
            endcase
        end
    end

endmodule
