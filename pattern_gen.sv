
module pattern_gen(
  input logic [9:0] col,
  input logic [9:0] row,
  input logic valid,
  input logic clk,
  output logic [5:0] rgb
);

  logic [24:0] timer = '0;
  logic [3:0] num = '0;

  logic [0:7] char_0_rom [0:7] = '{
    8'b00111100,
    8'b01000010,
    8'b01000010,
    8'b01000010,
    8'b01000010,
    8'b01000010,
    8'b01000010,
    8'b00111100  
  };
  
  logic [0:7] char_1_rom [0:7] = '{
    8'b00010000,
    8'b00110000,
    8'b00010000,
    8'b00010000,
    8'b00010000,
    8'b00010000,
    8'b00010000,
    8'b00111000  
  };
  
  logic [0:7] char_2_rom [0:7] = '{
    8'b00011000,
    8'b00100100,
    8'b00100100,
    8'b00000100,
    8'b00001000,
    8'b00010000,
    8'b00100000,
    8'b00111100  
  };
  
  logic [0:7] char_3_rom [0:7] = '{
    8'b00011000,
    8'b00100100,
    8'b00000100,
    8'b00000100,
    8'b00111000,
    8'b00000100,
    8'b00000100,
    8'b00111000  
  };
  
  logic [0:7] char_4_rom [0:7] = '{
    8'b00001000,
    8'b00011000,
    8'b00101000,
    8'b01001000,
    8'b01111100,
    8'b00001000,
    8'b00001000,
    8'b00001000  
  };
  
  logic [0:7] char_5_rom [0:7] = '{
    8'b00111100,
    8'b00100000,
    8'b00100000,
    8'b00111000,
    8'b00000100,
    8'b00000100,
    8'b00000100,
    8'b00111000  
  };
  
  logic [0:7] char_6_rom [0:7] = '{
    8'b00111000,
    8'b01000000,
    8'b01000000,
    8'b01111000,
    8'b01000100,
    8'b01000100,
    8'b01000100,
    8'b00111000  
  };
  
  logic [0:7] char_7_rom [0:7] = '{
    8'b01111110,
    8'b00000010,
    8'b00000010,
    8'b00000100,
    8'b00000100,
    8'b00001000,
    8'b00001000,
    8'b00001000  
  };
  
  logic [0:7] char_8_rom [0:7] = '{
    8'b00111100,
    8'b01000010,
    8'b01000010,
    8'b00111100,
    8'b01000010,
    8'b01000010,
    8'b01000010,
    8'b00111100  
  };
  
  logic [0:7] char_9_rom [0:7] = '{
    8'b00111100,
    8'b01000010,
    8'b01000010,
    8'b00111110,
    8'b00000010,
    8'b00000010,
    8'b00000010,
    8'b00111100  
  };
 
  localparam logic [9:0] X0 = 10'd256;
  localparam logic [9:0] Y0 = 10'd176;
  
  logic in_image;
  logic [9:0] rel_col, rel_row;
  logic [2:0] rom_col, rom_row;
  
  assign in_image = (col >= X0) && (col < X0 + 10'd128) && (row >= Y0) && (row < Y0 + 10'd128);
  
  assign rel_col = col - X0;
  assign rel_row = row - Y0;
  
  assign rom_col = rel_col[6:4];
  assign rom_row = rel_row[6:4];
  
  always_ff @(posedge clk) begin
    timer <= timer + 1;
    if (&timer) begin
        if (num == 9) begin
            num <= 0;
        end else begin
            num <= num + 1;
        end
    end
  end

  always_comb begin

    if (valid && in_image) begin
      if (num == 4'b0000 && char_0_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b0001 && char_1_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b0010 && char_2_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b0011 && char_3_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b0100 && char_4_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b0101 && char_5_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b0110 && char_6_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b0111 && char_7_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b1000 && char_8_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else if (num == 4'b1001 && char_9_rom[rom_row][rom_col]) begin
        rgb = 6'b111111;
      end else begin
        rgb = 6'b000000;
      end
      
    end else begin
      rgb = 6'b000000;
    end
    
  end
  
endmodule
