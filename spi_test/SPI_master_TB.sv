`timescale 1ns/1ps

module tb_SPI_master;
    logic       reset;
    logic       start;
    logic [7:0] data_to_send;
    logic [7:0] data_out;
    logic       clk;
    logic       busy;
    logic       SCK;
    logic       MOSI;
    logic       CS;
    logic       MISO;

    // Instantiate the SPI master
    SPI_master dut (
        .reset(reset),
        .start(start),
        .data_to_send(data_to_send),
        .data_out(data_out),
        .clk(clk),
        .busy(busy),
        .SCK(SCK),
        .MOSI(MOSI),
        .CS(CS),
        .MISO(MISO)
    );

    // 50 MHz system clock (20 ns period)
    initial clk = 1'b0;
    always #10 clk = ~clk;

    // Simple slave model: shifts out 8'h3C MSB-first while CS is low
    logic [7:0] slave_tx;
    int         bit_idx;

    always @(negedge CS or posedge reset) begin
        if (reset) begin
            slave_tx <= 8'h3C;
            bit_idx  <= 7;
            MISO     <= 1'b0;
        end else if (!CS) begin
            slave_tx <= 8'h3C;
            bit_idx  <= 7;
            MISO     <= slave_tx[7]; // MSB of 8'h3C (0011_1100) is 1
        end
    end

    always @(negedge SCK) begin
        if (!CS && bit_idx > 0) begin
            bit_idx <= bit_idx - 1;
            MISO    <= slave_tx[bit_idx - 1];
        end
    end

    // Stimulus and checks
    initial begin
        reset        = 1'b1;
        start        = 1'b0;
        data_to_send = 8'h00;

        repeat (3) @(posedge clk);
        reset = 1'b0;
        @(posedge clk);

        // Trigger one byte transfer: send 8'hA5 (1010_0101)
        @(negedge clk);
        data_to_send = 8'hA5;
        start        = 1'b1;

        @(negedge clk);
        start        = 1'b0;

        // Wait until busy goes low (transfer complete)
        fork
            begin
                @(negedge busy);
            end

            begin
                repeat(1000) @(posedge clk);
                $fatal(1, "SPI TIMEOUT: busy never went low!");
            end
        join_any
        disable fork;
        
        repeat (4) @(posedge clk);

        $display("Sent: 0x%02h | Received data_out: 0x%02h | CS: %b",
                 data_to_send, data_out, CS);

        if (data_out !== 8'h3C) begin
            $error("Mismatch: expected 8'h3C, got %h", data_out);
        end
        if (CS !== 1'b1) begin
            $error("Expected CS high after transfer, got %b", CS);
        end

        $finish;
    end
endmodule