module vga(
    input logic clk,
    output logic [9:0] row,
    output logic [9:0] col,
    output logic hsync,
    output logic vsync,
    output logic valid

);

initial begin
    col = 0;
    row = 0;
end

always_ff @(posedge clk) begin
    col <= col + 1;
    if (col == 10'b1100011111) begin
        col <= 10'b0000000000;
        if (row == 10'b1000001100) begin
            row <= 10'b0000000000;
        end else begin
            row <= row + 1;
        end
    end
end

always_comb begin
    if (col > 655 &&  col < 752) begin
        hsync = 0;
    end else begin
        hsync = 1;
    end

    if (row > 489 && row < 492) begin
        vsync = 0;
    end else begin
        vsync = 1;
    end

    if (col >= 0 && col < 640 && row >= 0 && row < 480) begin
        valid = 1;
    end else begin
        valid = 0;
    end
end

endmodule