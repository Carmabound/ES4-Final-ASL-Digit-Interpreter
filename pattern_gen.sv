// Code your design here

/*
Here is the fundamental idea of what I'm doing:

If I want to display a number to a monitor using VGA, there are two ways to do it. The first way is to write each individual line of code and its own dependencises. For example, let's use '2' as an example. If we use '2' then we can treat the bottom line as a one line, but we would have to make the curved part of the '2' line by line. This would essentially be a ton of trial and error, and although not conceptually hard, would be unbelievably repetitive and unneccessary. Instead, we are going to create a matrix.

Suppose we have a matrix like this:
00000000
00000000
00000000
00000000
00000000
00000000
00000000
00000000

We can display all numbers in this matrix using these patterns:
(I apologize for it being difficult to look at)

0:        1:        2:        3:        4:        5:        6:        7:
00111100  00010000  00011000  00011000  00001000  00111100  00111000  01111111
01000010  00110000  00100100  00100100  00011000  00100000  01000000  00000010
01000010  00010000  00100100  00000100  00101000  00100000  01000000  00000010
01000010  00010000  00000100  00000100  01001000  00111100  01111000  00000100
01000010  00010000  00001000  00111000  01111100  00000010  01000100  00000100
01000010  00010000  00010000  00000100  00001000  00000010  01000100  00001000
01000010  00010000  00100000  00000100  00001000  00000100  01000100  00001000
00111100  00111000  00111100  00111000  00001000  00111000  00111000  00001000

8:        9:
00111100  00111100
01000010  01000010
01000010  01000010
00111100  00111110
01000010  00000010
01000010  00000010
01000010  00000010
00111100  00011100

Now that we have the numbers in a matrix, with each row containing 8 bits and the matrix being 8 bits tall, we need to convert to a 640x480 size matrix.

This is easy because 8 * 80 = 640, and 8 * 60 = 480

So, we need to store the matrix, multiply by the given ratio (80x60) and then display this new converted matrix.

BETTER APPROACH:

One issue with displaying with the full monitor size of 640x480, is that the numbers are going to be really large. It shouldn't impact the display of the number itself, but it is unnecessary and would make the screen bloated. Instead what we can do is converted the 8x8 matrix to a 128x128 matrix that sits in the center of the 640x480 screen. A 8x8 matrix to a 128x128 matrix is also a really easy conversion since we just multiply by 16. This keeps the screen less cluttered, and it also makes the number jump out a little bit more

*/

module 8x8_display(
  input logic [9:0] col,
  input logic [9:0] row,
  input logic valid,
  input logic [3:0] num,
  output logic [5:0] rgb
);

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
  }
  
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
    8'b00111100,
    8'b00000010,
    8'b00000010,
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
    8'b01111111,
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
    8'b00011100  
  };
 
  localparam logic [9:0] X0 = 10'd256;
  localparam logic [9:0] Y0 = 10'd176;
  
  logic in_image;
  logic [9:0] rel_col, rel_row;
  logic [2:0] rom_col, rom_row;
  
  assign in_image = (col >= X0) && (col < X0 + 10'128) && (row >= Y0) && (row < Y0 + 10'128);
  
  assign rel_col = col - X0;
  assign rel_row = row - Y0;
  
  assign rom_col = rel_col[6:4];
  assign rom_row = rel_row[6:4];
  
  always_comb begin
    if (valid && in_image) begin
      if (num == 3'b000 && char_0_rom[rom_row][rom_col]) begin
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