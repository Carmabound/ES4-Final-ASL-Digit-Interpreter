"""Convert the 0-9 sign dataset (square photos, e.g. 400 x 400) into 32 x 24 black-and-white grids.

Usage:
    python convert_dataset.py path/to/Dataset

The dataset folder must contain subfolders 0, 1, ..., 9 (photos directly inside,
or inside an "Input Images - Sign N" subfolder).
Creates:
    grids.npz          all grids + labels, used by compare_filters.py
    grid_preview.png   a sample of grids per digit, so you can check they look right
"""
import os
import sys
import glob
import numpy as np
import cv2
from preprocess import to_grid, FRAME_W, FRAME_H

# The dataset photos may have a LIGHT background with a darker hand.
# Our grid rule marks BRIGHT pixels as hand, so for light backgrounds set INVERT = True.
# Check grid_preview.png: the hand should be white on black.
INVERT = False

DIGITS = "0123456789"


def pad_to_camera_shape(img):
    """Dataset photos are square (400 x 400) but the camera is 4:3 (320 x 240).
    Stretching would make hands look wider than on the real camera, so instead
    add background-colored strips on the left and right, then let to_grid resize."""
    h, w = img.shape[:2]
    target_w = int(round(h * FRAME_W / FRAME_H))          # 400 -> 533
    if target_w <= w:
        return img
    border = np.concatenate([img[0], img[-1], img[:, 0], img[:, -1]])
    bg = np.median(border, axis=0).astype(np.uint8).tolist()   # typical edge color
    left = (target_w - w) // 2
    return cv2.copyMakeBorder(img, 0, 0, left, target_w - w - left,
                              cv2.BORDER_CONSTANT, value=bg)


def convert(dataset_dir):
    X, y = [], []
    for label, d in enumerate(DIGITS):
        paths = []
        # Use only the real photos ("Input Images - Sign N"), not the
        # "Output Images" that have a skeleton drawn on top. If a dataset has
        # the photos directly in the digit folder, those are used instead.
        folders = glob.glob(os.path.join(dataset_dir, d, "Input Images*")) or [os.path.join(dataset_dir, d)]
        for folder in folders:
            for ext in ("*.jpg", "*.JPG", "*.jpeg", "*.JPEG", "*.png", "*.PNG"):
                paths += glob.glob(os.path.join(folder, ext))
        print(f"digit {d}: {len(paths)} photos")
        for p in sorted(set(paths)):
            img = cv2.imread(p)
            if img is None:
                continue
            if INVERT:
                img = 255 - img
            X.append(to_grid(pad_to_camera_shape(img)))
            y.append(label)
    return np.array(X, dtype=np.uint8), np.array(y)


def save_preview(X, y, per_digit=8, scale=6):
    rows = []
    for label in range(len(DIGITS)):
        idx = np.where(y == label)[0][:per_digit]
        tiles = [cv2.resize(X[i] * 255, (32 * scale, 24 * scale), interpolation=cv2.INTER_NEAREST)
                 for i in idx]
        while len(tiles) < per_digit:
            tiles.append(np.zeros((24 * scale, 32 * scale), np.uint8))
        tiles = [cv2.copyMakeBorder(t, 2, 2, 2, 2, cv2.BORDER_CONSTANT, value=128) for t in tiles]
        rows.append(np.hstack(tiles))
    cv2.imwrite("grid_preview.png", np.vstack(rows))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python convert_dataset.py path/to/Dataset")
    X, y = convert(sys.argv[1])
    if len(X) == 0:
        raise SystemExit("No photos found. Check the folder path (it should contain folders 0 to 9).")
    np.savez("grids.npz", X=X, y=y)
    save_preview(X, y)
    print(f"Saved {len(X)} grids to grids.npz")
    print("Open grid_preview.png: one row per digit (0 at top). Hands should be white on black.")
