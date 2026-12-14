"""Turns one camera photo into the 32 x 24 black-and-white grid.

Both capture.py and compare_filters.py use this, so training data is
always converted the same way. The FPGA must do exactly these steps too.
"""
import numpy as np
import cv2

FRAME_W, FRAME_H = 320, 240   # same size as the Arducam photo
GRID_W, GRID_H = 32, 24       # grid the CNN sees
BLOCK = 10                    # each grid square = 10 x 10 pixels

BRIGHTNESS_THRESHOLD = 80     # pixel brighter than this = hand (0 to 255)
FILL_THRESHOLD = 50           # square = 1 if more than 50 of its 100 pixels are hand


def to_grid(bgr_image):
    """Photo (any size, OpenCV BGR color) -> 24 x 32 array of 0s and 1s."""
    img = cv2.resize(bgr_image, (FRAME_W, FRAME_H)).astype(np.int32)
    b, g, r = img[..., 0], img[..., 1], img[..., 2]
    brightness = (r + 2 * g + b) // 4          # same formula the FPGA uses
    hand = brightness > BRIGHTNESS_THRESHOLD
    counts = hand.reshape(GRID_H, BLOCK, GRID_W, BLOCK).sum(axis=(1, 3))
    return (counts > FILL_THRESHOLD).astype(np.uint8)
