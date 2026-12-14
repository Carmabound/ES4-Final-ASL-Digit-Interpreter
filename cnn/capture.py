"""Collect training photos with your laptop webcam.

Left: what the camera sees. Right: the 32 x 24 grid the CNN will see.
Make a sign, then press its number key (0 to 9) to save a photo of it.
Press q to quit. Photos go into data/0 ... data/9.
"""
import os
import time
import cv2
import numpy as np
from preprocess import to_grid, FRAME_W, FRAME_H

DATA_DIR = "data"
SIGNS = "0123456789"

for s in SIGNS:
    os.makedirs(os.path.join(DATA_DIR, s), exist_ok=True)

cap = cv2.VideoCapture(0)
if not cap.isOpened():
    raise SystemExit("Could not open the webcam. Close other apps using it and try again.")

while True:
    ok, frame = cap.read()
    if not ok:
        break
    photo = cv2.resize(frame, (FRAME_W, FRAME_H))
    grid = to_grid(photo)
    grid_big = cv2.resize(grid * 255, (FRAME_W, FRAME_H), interpolation=cv2.INTER_NEAREST)
    view = np.hstack([photo, cv2.cvtColor(grid_big, cv2.COLOR_GRAY2BGR)])

    counts = [len(os.listdir(os.path.join(DATA_DIR, s))) for s in SIGNS]
    text = "saved  " + "  ".join(f"{s}:{c}" for s, c in zip(SIGNS, counts))
    cv2.putText(view, text, (10, FRAME_H - 10), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 0), 1)
    cv2.imshow("Press 0-9 to save, q to quit", view)

    key = cv2.waitKey(1) & 0xFF
    if key == ord("q"):
        break
    if ord("0") <= key <= ord("9"):
        sign = chr(key)
        name = f"{int(time.time() * 1000)}.png"
        cv2.imwrite(os.path.join(DATA_DIR, sign, name), photo)   # save the photo, not the grid
        print(f"saved sign {sign}")

cap.release()
cv2.destroyAllWindows()
