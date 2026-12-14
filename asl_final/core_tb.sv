// Feeds asl_core the grid files the way the SD reader would, and checks each answer.
`timescale 1ns/1ps
module tb_core;
    logic clk = 0, rstn = 0;
    always #5 clk = ~clk;
    logic start, ready = 0, file_done = 0, file_found = 0, outen = 0;
    logic [7:0] outbyte = 0, file_index, phase, name_len; logic [127:0] name;
    logic [3:0] digit; logic digit_valid, showing, error;
    asl_core #(.TICK(10), .SHOW_TICKS(4)) dut (.*);

    logic [7:0] files [0:7679];
    logic [7:0] buf1 [0:767];
    initial for (int f = 0; f < 10; f++) begin
        int fd; string n; $sformat(n, "sd_card/grid_%0d.bin", f);
        fd = $fopen(n, "rb"); void'($fread(buf1, fd)); $fclose(fd);
        for (int k = 0; k < 768; k++) files[f*768+k] = buf1[k];
    end

    // fake reader: ready -> accept start -> stream 768 bytes slowly -> file_done
    initial begin
        #50 rstn = 1;
        forever begin
            @(posedge clk) ready <= 1;
            do @(posedge clk); while (!start);
            ready <= 0;
            repeat (20) @(posedge clk);
            for (int k = 0; k < 768; k++) begin
                @(posedge clk) begin outen <= 1; outbyte <= files[file_index*768+k]; end
                @(posedge clk) outen <= 0;
                repeat (3) @(posedge clk);
            end
            repeat (5) @(posedge clk);
            @(posedge clk) begin file_done <= 1; file_found <= 1; end
            @(posedge clk) file_done <= 0;
        end
    end

    int n = 0, ok = 0;
    always @(posedge clk) if (dut.state == dut.S_WAIT && dut.cnn_done) begin
        $display("file grid_%0d.bin -> CNN says %0d", dut.file_index, dut.cnn_digit);
        if (dut.cnn_digit == dut.file_index) ok++;
        n++;
        if (n == 12) begin $display("%0d / 12 correct (two files read twice to check the loop wraps)", ok); $finish; end
    end
endmodule
