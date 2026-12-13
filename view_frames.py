# view_frames.py   (uses Pillow, which you already installed)
from PIL import Image

SLOT = 20480            # bytes per image slot (40 sectors x 512)
W, H = 160, 120

data = open("frames.bin", "rb").read()
count = len(data) // SLOT
print(count, "images found")

# One PNG per image, plus a single sheet showing all of them
sheet = Image.new("L", (W * 5, H * 2))
for n in range(count):
    pixels = data[n * SLOT : n * SLOT + W * H]      # ignore the padding
    img = Image.frombytes("L", (W, H), pixels)
    img.save(f"preview_{n}.png")
    sheet.paste(img, ((n % 5) * W, (n // 5) * H))

sheet.save("preview_all.png")