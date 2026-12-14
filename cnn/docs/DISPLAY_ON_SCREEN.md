# Showing the ASL hand images on the VGA screen

How the FPGA draws the stored hand image and the CNN's digit on the monitor.

![What the monitor shows](demo_screen_mockup.png)

*Real test images and the answers our CNN gives for them.*

## The idea: one rule, not pixel-by-pixel code

A VGA monitor draws 640 x 480 pixels, row by row, 60 times a second. The VGA module
gives two counters, `x` (0-639) and `y` (0-479): the pixel being drawn right now.

We never code pixels one by one. We write ONE rule for "what color is pixel (x, y)?"
and the hardware applies it to every pixel automatically as `x` and `y` sweep the screen.

Each square of the 32 x 24 hand grid is drawn as a 16 x 16 block, so the image becomes
512 x 384 pixels on the left of the screen. Dividing by 16 in hardware is free: drop
the last 4 bits.

## Drawing the hand image

```systemverilog
// x (0-639) and y (0-479) come from the VGA module
// image_number = which stored image is showing (changed by the button)

// 1. Is this pixel inside the hand image? (32 x 24 squares x 16 pixels = 512 x 384)
assign in_image = (x < 512) && (y < 384);

// 2. Which square? row = y / 16 -> y[8:4], col = x / 16 -> x[8:4]
assign image_addr = {image_number, y[8:4], x[8:4]};

// 3. Image ROM: is that square white (1) or black (0)?
//    16 images x 1024 addresses = 16384 bits
rom #(.WORD_SIZE(1), .N_WORDS(16384), .ADDR_WIDTH(14), .FILE("images.mem"))
    image_rom_vga (.clk(clk), .r_addr(image_addr), .r_data(image_bit));

// 4. Choose the color: image on the left, digit on the right
assign white = in_image ? image_bit : digit_pixel;
assign rgb   = white ? 12'hFFF : 12'h000;
```

Every pixel inside one 16 x 16 block computes the same `y[8:4], x[8:4]`, so they all
read the same square from the ROM. That's how each square gets blown up for free.

## Drawing the digit on the right

A font ROM stores each digit 0-9 as an 8 x 8 grid of on/off squares. Stretched 16x,
it becomes a 128 x 128 digit in the right panel:

```systemverilog
// Digit box: x = 512..639, y = 128..255
assign in_digit    = (x >= 512) && (y >= 128) && (y < 256);
assign font_addr   = {digit, y[6:4], x[6:4]};   // which digit, row, column
assign digit_pixel = in_digit ? font_bit : 1'b0;
```

`digit` comes straight from the CNN, so when the CNN's answer changes, the drawn
number changes.

## Where the pixel data comes from

- `images.mem`: Python writes the 16 hand grids (from our test set) as 1s and 0s.
- `font.mem`: Python writes the 10 digit shapes (or we use a font from the VGA lab).

Nobody types pixels. The files are baked into the FPGA's ROMs at build time.

## Small detail

The ROM answers one clock late, so the picture shifts right by 1 pixel. It's not
visible, but delaying the VGA sync signals by one tick fixes it exactly.
