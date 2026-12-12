//hi! bellow is pasted from MIT, i will edit it accordingly & add my comments.
//this link was also referenced for editing/interpreting commands used: https://elm-chan.org/docs/mmc/mmc_e.html#pinout
//specifically focus on the sections under SDC, SDHC, and SPI.

/* SD Card controller module. Allows reading from and writing to a microSD card
through SPI mode. */

`timescale 1ns / 1ps

module sd_controller(
    //let's take a look at the logic that was defined here....  

    output logic sd_cs, // Connect to CS on card reader
    output logic sd_mosi, // Connect to MOSI (DI) on card reader
    input logic  sd_miso, // Connect to MISO (DO) on card reader
    output logic sd_SCLK, // Connect to SCK

    //this is the accompanying logic for reading. this is what will help our commands do what they need to do.

    input logic rd,   //this is the trigger for reading the information on the card. 
                //When [ready] is HIGH, asseting [rd] will 
                // begin a 512-byte (block length) READ operation at [address]. 
                // [byte_available] will transition HIGH as a new byte has been
                // read from the SD card. The byte is presented on [dout].
    output logic [7:0] dout, // Data output for READ operation. the byte has been read.
    output logic byte_available, // A new byte has been presented on [dout].

    //the write logic that was implemented here has been deleted as we will not need it.

    input logic reset, // Resets controller on assertion (will call CMD 0)
    output logic ready, // HIGH if the SD card is ready for a read or write operation.
    input logic [31:0] address,   // this is a block number. the size goes up to 32 bits.
    input logic clk,  // 25 MHz clock, this still applies to what we're using
    output logic [4:0] status // For debug purposes: Current state of controller.
);

    //in SystemVerilog, parameters are used to pass constants that are local to a module. see: https://vlsiverify.com/system-verilog/systemverilog-parameters/
    //the numbers that are assigned to these parameters have no meaning, rather it is for the hardware to know what state it is in.
    parameter RST = 0; //reset
    parameter INIT = 1; //initialize
    parameter CMD0 = 2; //goes idle
    parameter CMD55 = 3; //leading command of ACMD41.
    parameter ACMD41 = 4; //Initiate initialization process. should follow up with CMD55.
    parameter POLL_CMD = 5;
    parameter CMD_58 = 6; //Reads the OCR
    
    parameter IDLE = 7;
    parameter READ_SINGLE_BLOCK = 8; //single-block read this is CMD17. AKA READ_BLOCK //parameter READ_BLOCK = 7;
    parameter READ_BLOCK_WAIT = 9; //this follows CMD17 (single-block read) because the card needs time to get the data.
    parameter READ_BLOCK_DATA = 10; //recieves the block (a micro SD block is 512 bytes) and reads it.
    parameter READ_BLOCK_CRC = 11; //recieves the CRC (cyclic redundancy check) bytes. for context: an extra byte at the 
                                //end of a message, calculated from other bytes, and lets the recieer detect transmission errors
    parameter SEND_CMD = 12; //this parameter actually sends the command, since the CMD states only prepare
    parameter RECEIVE_BYTE_WAIT = 13; //the card won't reply instantly so this is sent until the card has responded.
    parameter RECEIVE_BYTE = 14; //the card has responded!

    //the write parameters that were here are deleted because our controller only reads. as we needed a legit card reader to write the stuff onto the card, its not feasible to write the SV for it in.
    //below is more logic that is declared. (has not need reviewed yet)

    logic [4:0] state = RST; //this is our current step. specifically it sets our current step to reset so that the controller also starts at reset
    assign status = state; //this can be used for debugging purposes. basically it is set to the state, so we could potentially
    logic [4:0] return_state; //certain helpers, like SEND_CMD, are used several times throughout the code. return_state tells state where to go after it is done preforming a certain helper function
    logic sclk_sig = 0; //the clock signal sent to the SD card. the controller makes the clock itself by flipping it sclk_sig <= ~sclk_sig. it needs to be flipped two times, so main clock is 2 times speed of SD clock
    logic [55:0] cmd_out; //the command waiting to be sent out, 7 bytes. idle, CMD #, argument (4 bytes), CRC. it shifts left one bit per clock.
    logic [7:0] recv_data; //revieves the bits. the card's reply to a command and the image data pass through here
    
    logic [9:0] byte_counter; //this counts the bytes left in the 512 byte block
    logic [9:0] bit_counter; //this counts the bits, but is more accurately a countdown timer. a cmd is 56 bits, minus 1. byte is 8, minus 1. counts over the required 74 pulses. (2 flips per pulse)
    
    logic [26:0] boot_counter = 27'd100_000_000; //the controller sits in rest and counts down from the number so that the card can settle, reduced from 27'd100_000_000 to 27'd200_000

    //-----------------------------------------------------------------------

    //okay so this is basically one really big state machine.
    //on every rising clk edge, it looks at state, does the work for that step, then picks the next step
    //a LARGEEEE portion of this was deleted because it had a write function that we are not using

    always @(posedge clk) begin
        if(reset == 1) begin //basic reset -- happens if reset is high, otherwise normal operation
            state <= RST;
            sclk_sig <= 0;
            boot_counter <= 27'd100_000_000;
        end
        else begin
            case(state)
                RST: begin //RST state. counts the boot counter down to zero. this basically sets up all of our starting values
                    if(boot_counter == 0) begin //this is the countdown I mentioned
                        sclk_sig <= 0;
                        cmd_out <= {56{1'b1}};
                        byte_counter <= 0;
                        byte_available <= 0;
                        bit_counter <= 160;
                        sd_cs <= 1;
                        state <= INIT;
                    end
                    else begin
                        boot_counter <= boot_counter - 1; //counter
                    end
                end
                INIT: begin //this is where we flip the card (160 times) this gives us 80 pulses, which is over 74 and therefore enough to wake up the sd card. this happens when cs is high. when its low, it moves on to the next step
                    if(bit_counter == 0) begin
                        sd_cs <= 0;
                        state <= CMD0;
                    end
                    else begin
                        bit_counter <= bit_counter - 1;
                        sclk_sig <= ~sclk_sig; //the literal flipping, as mentioned for the clock (sd clock is half od the main clock)
                    end
                end
                CMD0: begin //loads the cmd to go idle into cmd out. it also sets the bit counter to 55 (we send 56 bits)
                    cmd_out <= 56'hFF_40_00_00_00_00_95;
                    bit_counter <= 55;
                    return_state <= CMD55; //initalizes the process, basically putting us into SPI mode once we jump to SEND_CMD in the next line
                    state <= SEND_CMD;
                end
                CMD55: begin //goes hand & hand w/ ACMD41. tells the card that the next command will be an application command
                    cmd_out <= 56'hFF_77_00_00_00_00_01;
                    bit_counter <= 55;
                    return_state <= ACMD41;
                    state <= SEND_CMD;
                end
                ACMD41: begin //goes hand & hand w/ CMD55. //tells the SD card to start its internal set up
                    cmd_out <= 56'hFF_69_00_00_00_00_01;
                    bit_counter <= 55;
                    return_state <= POLL_CMD;
                    state <= SEND_CMD;
                end
                POLL_CMD: begin //checks bit 0 of the reply from the card. if its low that means its ready and we can head over to idle step, if not we head back to CMD55 and try it again
                    if(recv_data[0] == 0) begin
                        state <= IDLE;
                    end
                    else begin
                        state <= CMD55;
                    end
                end
                IDLE: begin
                    if(rd == 1) begin
                        state <= READ_SINGLE_BLOCK;
                    end
                    else begin
                        state <= IDLE;
                    end
                end
                READ_SINGLE_BLOCK: begin
                    cmd_out <= {16'hFF_51, address, 8'hFF};
                    bit_counter <= 55;
                    return_state <= READ_BLOCK_WAIT;
                    state <= SEND_CMD;
                end
                READ_BLOCK_WAIT: begin
                    if(sclk_sig == 1 && sd_miso == 0) begin
                        byte_counter <= 511;
                        bit_counter <= 7;
                        return_state <= READ_BLOCK_DATA;
                        state <= RECEIVE_BYTE;
                    end
                    sclk_sig <= ~sclk_sig;
                end
                READ_BLOCK_DATA: begin
                    dout <= recv_data;
                    byte_available <= 1;
                    if (byte_counter == 0) begin
                        bit_counter <= 7;
                        return_state <= READ_BLOCK_CRC;
                        state <= RECEIVE_BYTE;
                    end
                    else begin
                        byte_counter <= byte_counter - 1;
                        return_state <= READ_BLOCK_DATA;
                        bit_counter <= 7;
                        state <= RECEIVE_BYTE;
                    end
                end
                READ_BLOCK_CRC: begin
                    bit_counter <= 7;
                    return_state <= IDLE;
                    state <= RECEIVE_BYTE;
                end
                SEND_CMD: begin
                    if (sclk_sig == 1) begin
                        if (bit_counter == 0) begin
                            state <= RECEIVE_BYTE_WAIT;
                        end
                        else begin
                            bit_counter <= bit_counter - 1;
                            cmd_out <= {cmd_out[54:0], 1'b1};
                        end
                    end
                    sclk_sig <= ~sclk_sig;
                end
                RECEIVE_BYTE_WAIT: begin
                    if (sclk_sig == 1) begin
                        if (sd_miso == 0) begin
                            recv_data <= 0;
                            bit_counter <= 6;
                            state <= RECEIVE_BYTE;
                        end
                    end
                    sclk_sig <= ~sclk_sig;
                end
                RECEIVE_BYTE: begin
                    byte_available <= 0;
                    if (sclk_sig == 1) begin
                        recv_data <= {recv_data[6:0], sd_miso};
                        if (bit_counter == 0) begin
                            state <= return_state;
                        end
                        else begin
                            bit_counter <= bit_counter - 1;
                        end
                    end
                    sclk_sig <= ~sclk_sig;
                end
            endcase
        end
    end

    assign sd_SCLK = sclk_sig;
    assign sd_mosi = cmd_out[55];
    assign ready = (state == IDLE);
endmodule
