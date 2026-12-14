// The state machine that runs the CNN, one small step at a time.
//
// Counters replace the Python for-loops. Every step takes 2 clocks:
//   *_ADDR state: send addresses to the memories
//   *_ACC  state: the data has arrived, so the math units use it
// (memories answer one clock after you give them an address)
module controller (
    input  logic        clk,
    input  logic        rst,
    input  logic        start,

    // to the grid RAM and filter ROMs
    output logic [9:0]  grid_addr,
    output logic [5:0]  conv_w_addr,
    output logic [1:0]  conv_b_addr,

    // to conv_unit
    output logic        conv_en,
    output logic        first_square,
    output logic        last_square,
    output logic        first_position,

    // to the pooled RAM
    output logic        pool_we,
    output logic [9:0]  pool_waddr,
    output logic [9:0]  pool_raddr,

    // to the dense ROMs and dense_unit
    output logic [12:0] dense_w_addr,
    output logic [3:0]  dense_b_addr,
    output logic        dense_en,
    output logic        first_input,
    output logic        last_input,
    output logic [3:0]  digit_index,

    output logic        busy,
    output logic        finish        // high for one clock at the end
);

    // States
    localparam IDLE       = 3'd0;
    localparam CONV_ADDR  = 3'd1;
    localparam CONV_ACC   = 3'd2;
    localparam CONV_WRITE = 3'd3;
    localparam DENSE_ADDR = 3'd4;
    localparam DENSE_ACC  = 3'd5;
    localparam FINISH     = 3'd6;

    logic [2:0] state;

    // Filter stage counters
    logic [1:0] f;        // filter 0..3
    logic [3:0] pr;       // pooled row 0..10
    logic [3:0] pc;       // pooled column 0..14
    logic       dr, dc;   // which of the 2x2 pooling positions
    logic [1:0] kr, kc;   // which of the 3x3 filter squares

    // Dense stage counters
    logic [3:0]  d;       // digit 0..9
    logic [9:0]  i;       // pooled value 0..659
    logic [12:0] wa;      // dense weight address 0..6599 (= d*660 + i)

    // Grid square under the filter: row 2*pr+dr+kr, column 2*pc+dc+kc
    logic [4:0] row, col;
    assign row       = 2 * pr + dr + kr;
    assign col       = 2 * pc + dc + kc;
    assign grid_addr = row * 32 + col;

    assign conv_w_addr = f * 9 + kr * 3 + kc;
    assign conv_b_addr = f;

    assign conv_en        = (state == CONV_ACC);
    assign first_square   = (kr == 0 && kc == 0);
    assign last_square    = (kr == 2 && kc == 2);
    assign first_position = (dr == 0 && dc == 0);

    // Pooled values are stored in the same order as Keras: (row*15 + col)*4 + filter
    assign pool_we    = (state == CONV_WRITE);
    assign pool_waddr = (pr * 15 + pc) * 4 + f;
    assign pool_raddr = i;

    assign dense_w_addr = wa;
    assign dense_b_addr = d;
    assign dense_en     = (state == DENSE_ACC);
    assign first_input  = (i == 0);
    assign last_input   = (i == 659);
    assign digit_index  = d;

    assign busy   = (state != IDLE);
    assign finish = (state == FINISH);

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
        end else begin
            case (state)

            IDLE: begin
                if (start) begin
                    f <= 0; pr <= 0; pc <= 0;
                    dr <= 0; dc <= 0; kr <= 0; kc <= 0;
                    state <= CONV_ADDR;
                end
            end

            // ---------------- filter + pooling stage ----------------
            CONV_ADDR: state <= CONV_ACC;

            CONV_ACC: begin
                state <= CONV_ADDR;
                // move to the next of the 9 filter squares
                if (kc < 2) begin
                    kc <= kc + 1;
                end else if (kr < 2) begin
                    kc <= 0;
                    kr <= kr + 1;
                end else begin
                    // all 9 squares done: next pooling position
                    kc <= 0;
                    kr <= 0;
                    if (dc == 0) begin
                        dc <= 1;
                    end else if (dr == 0) begin
                        dc <= 0;
                        dr <= 1;
                    end else begin
                        // all 4 positions done: store the pooled value
                        dc <= 0;
                        dr <= 0;
                        state <= CONV_WRITE;
                    end
                end
            end

            CONV_WRITE: begin
                state <= CONV_ADDR;
                // move to the next pooled value
                if (pc < 14) begin
                    pc <= pc + 1;
                end else if (pr < 10) begin
                    pc <= 0;
                    pr <= pr + 1;
                end else if (f < 3) begin
                    pc <= 0;
                    pr <= 0;
                    f <= f + 1;
                end else begin
                    // filter stage finished
                    d <= 0;
                    i <= 0;
                    wa <= 0;
                    state <= DENSE_ADDR;
                end
            end

            // ---------------------- dense stage ----------------------
            DENSE_ADDR: state <= DENSE_ACC;

            DENSE_ACC: begin
                state <= DENSE_ADDR;
                wa <= wa + 1;
                if (i < 659) begin
                    i <= i + 1;
                end else begin
                    // finished one digit
                    i <= 0;
                    if (d < 9) d <= d + 1;
                    else       state <= FINISH;
                end
            end

            FINISH: state <= IDLE;

            default: state <= IDLE;
            endcase
        end
    end
endmodule
