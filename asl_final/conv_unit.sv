// Filter + ReLU + max pooling math.
//
// For one pooled value, the controller feeds 4 positions x 9 squares.
// Each square: if the pixel is 1, add the filter weight to the total.
// After the 9th square of a position, keep the biggest total so far.
// "best" starts at 0 for each pooled value, so negative totals never win.
// That is the ReLU.
module conv_unit #(
    parameter SHIFT = 1          // from cnn_params.svh (made by export_fpga.py)
) (
    input  logic       clk,
    input  logic       en,              // do one square this clock
    input  logic       pixel,           // the grid square: 0 or 1
    input  logic [7:0] weight,          // filter weight (signed number)
    input  logic [15:0] bias,           // filter bias (signed number)
    input  logic       first_square,    // first of the 9 squares
    input  logic       last_square,     // last of the 9 squares
    input  logic       first_position,  // first of the 4 pooling positions
    output logic [7:0] pooled_value     // result to store in the pooled RAM
);

    logic signed [15:0] total;   // running total for one filter position
    logic signed [15:0] best;    // biggest total of the 4 positions
    logic signed [15:0] start_value, new_total, best_so_far;

    // Weights can be negative, so they are treated as signed numbers
    assign start_value = first_square ? $signed(bias) : total;
    assign new_total   = pixel ? start_value + $signed(weight) : start_value;
    assign best_so_far = first_position ? 16'sd0 : best;

    always @(posedge clk) begin
        if (en) begin
            total <= new_total;
            if (last_square) begin
                if (new_total > best_so_far) best <= new_total;
                else                         best <= best_so_far;
            end
        end
    end

    // Divide by 2^SHIFT and cap at 255 so it fits in 8 bits
    logic signed [15:0] shifted;
    assign shifted = best >>> SHIFT;
    assign pooled_value = (shifted > 255) ? 8'd255 : shifted[7:0];
endmodule
