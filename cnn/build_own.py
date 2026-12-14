import glob, numpy as np, cv2
from PIL import Image, ImageOps
from hand_grid import hand_mask, mask_to_grid, to_grid
rng = np.random.default_rng(0)
fs = sorted(glob.glob("/mnt/user-data/uploads/ES4-Final-ASL-Digit-Interpreter/hand gestures/*.jpeg"))
Xo, yo, Xa, ya = [], [], [], []
for label, f in enumerate(fs):                       # IMG_5326..5335 = digits 0..9
    im = ImageOps.exif_transpose(Image.open(f)).convert("RGB"); im.thumbnail((800, 800))
    bgr = cv2.cvtColor(np.array(im), cv2.COLOR_RGB2BGR)
    m = hand_mask(bgr)
    Xo.append(mask_to_grid(m)); yo.append(label)
    h, w = m.shape
    for _ in range(300):                             # augmented copies
        ang = rng.uniform(-20, 20); sc = rng.uniform(0.9, 1.1)
        M = cv2.getRotationMatrix2D((w / 2, h / 2), ang, sc)
        mm = cv2.warpAffine(m, M, (w, h))
        if rng.random() < 0.3:
            k = np.ones((int(rng.integers(3, 12)),) * 2, np.uint8)
            mm = cv2.dilate(mm, k) if rng.random() < 0.5 else cv2.erode(mm, k)
        g = mask_to_grid(mm, cut=rng.uniform(1.3, 2.0), height=rng.uniform(190, 235))
        g = np.roll(g, (int(rng.integers(-2, 3)), int(rng.integers(-3, 4))), axis=(0, 1))
        Xa.append(g); ya.append(label)
np.savez("own.npz", Xo=np.array(Xo), yo=np.array(yo), Xa=np.array(Xa), ya=np.array(ya))
print(len(Xa), "augmented grids")
