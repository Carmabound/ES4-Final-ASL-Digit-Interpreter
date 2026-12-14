module SPI_master ( //the card reader is the S & the FPGA is the M
    input logic reset, //reset
    input logic start,
    input logic [7:0] data_to_send, 
    output logic [7:0] data_out, 
    input logic clk, //FPGA clock
    output logic busy,

    output logic SCK, //SPI clock
    output logic MOSI, //SPI master out, slave in
    output logic CS, //SPI chip select
    input logic MISO //SPI master in, slave out
    );

    logic [7:0] shift_out;
    logic [7:0] shift_in;
    logic [2:0] bit_cnt;

    typedef enum logic [1:0] {IDLE, HIGH, LOW} statetype;
    statetype state, nextstate;

    //so here's some explanation:
    //when the state machine is idle, no bits are being processed yet.
    //when it's high, it's go time :)
    //then when it's low, it means that the state machine has finished processing
    //the byte.
    always_comb begin
    case(state)
        IDLE: if (start) nextstate = HIGH;
            else nextstate = IDLE;
        HIGH: nextstate = LOW;
        LOW: if (bit_cnt == 3'd0) nextstate = IDLE;
            else nextstate = HIGH;
        default: nextstate = IDLE;
    endcase
    end

always_ff @(posedge clk) begin
  if (reset) begin
        busy <= 1'b0; //nothing is being processed
        SCK <= 1'b0; //low SPI clock
        MOSI <= 1'b1; //default
        CS <= 1'b1; //inactive according to info: https://envistiamall.com/products/micro-sd-tf-memory-card-reader-module-with-spi-interface
        data_out <= 8'h00;
        shift_out <= 8'hFF; //holding bits coming from the master (MOSI)
        shift_in <= 8'h00; //holding bits coming from the slave (MISO)
        bit_cnt <= 3'd0; //what bit out of 8 is being shifted?
        state <= IDLE;
  end else begin
        case (state)
            IDLE: begin
                SCK  <= 1'b0; //low SPI clock
                busy <= 1'b0; //nothing is still being processed..
                CS <= 1'b1; 
                if (start) begin
                    busy <= 1'b1; //system is busy as soon as processing begins
                    CS <= 1'b0; //now we're active
                    shift_out <= data_to_send; //the data to send to the slave is preparing to be shifted out.
                    shift_in <= 8'h00; //this is for the new bits coming to the master
                    bit_cnt <= 3'd7; //the 8th bit from the byte is being shfited (countdown)
                    MOSI <= data_to_send[7]; //ready to go to MOSI 
                end
             end
            HIGH: begin
                SCK <= 1'b1; //the clock is high as the real work is beginning >:)
                shift_in <= {shift_in[6:0], MISO}; //the next bit that is incoming to the master should be prepared to get shifted in
            end
            LOW: begin
                SCK <= 1'b0; //the clock is low as the bit has finished being processed :P
                if (bit_cnt == 3'd0) begin
                    data_out <= shift_in; //send more data in
                    CS <= 1'b1; //byte is done, so the reader is inactive.
                end else begin
                    //the idea is: the most significant bit that was in shift_out has gotten shifted, so you have to push the data to send
                    // out to the slave forward (to the left) so the next significant bit can be shifted out for the next cycle
                    bit_cnt <= bit_cnt - 3'd1; //one bit has successfuly been processed, so there is 1 less to do.

                    //this line below:
                    //when we start we bring in the byte (8 bits total) that we are going to shift to the slave.
                    //so until that entire byte gets shifted, nothing should get shifted into shift_out because once it is completely empty
                    //(the byte has been sucessfully shifted to the slave) then we bring in the new byte
                    shift_out <= {shift_out[6:0], 1'b0};

                    MOSI <= shift_out[6]; //there's always gonna be a bit here since all the bits are getting pushed forward
                end
            end
        endcase
        state <= nextstate;
  end
end
endmodule

//SPI master can be used on the camera
