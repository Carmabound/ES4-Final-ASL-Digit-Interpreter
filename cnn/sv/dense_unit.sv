// Dense layer math + picking the highest score.
//
// For each digit, the controller feeds 660 (weight, value) pairs.
// Score = bias + sum of weight * value.
// After the 660th pair, if the score beats the best so far, remember the digit.
module dense_unit (
    input  logic        clk,
    input  logic        en,           // do one multiply-add this clock
    input  logic [7:0]  weight,       // dense weight (signed number)
    input  logic [7:0]  value,        // pooled value (0 to 255)
    input  logic [31:0] bias,         // dense bias (signed number)
    input  logic        first_input,  // first of the 660 pairs for this digit
    input  logic        last_input,   // last of the 660 pairs
    input  logic [3:0]  digit,        // which digit is being scored
    output logic [3:0]  best_digit    // digit with the highest score so far
);

    logic signed [31:0] score;        // running score for this digit
    logic signed [31:0] best_score;
    logic signed [31:0] start_value, new_score;
    logic signed [16:0] product;

    // weight can be negative; value is always positive (extra 0 bit in front)
    assign product     = $signed(weight) * $signed({1'b0, value});
    assign start_value = first_input ? $signed(bias) : score;
    assign new_score   = start_value + product;

    always @(posedge clk) begin
        if (en) begin
            score <= new_score;
            if (last_input) begin
                if (digit == 0 || new_score > best_score) begin
                    best_score <= new_score;
                    best_digit <= digit;
                end
            end
        end
    end
endmodule
