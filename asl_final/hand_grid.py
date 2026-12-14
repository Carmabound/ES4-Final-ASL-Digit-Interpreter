"""Photo -> 32x24 grid for photos taken against a light/busy background.
Finds the hand by skin color, removes the forearm, then scales and centers the
hand to match the Kaggle training grids (hand ~22 of 24 rows tall, centered)."""
import numpy as np, cv2

CUT = 1.6   # keep fingertips down to CUT x hand width (drops the forearm)

def hand_mask(bgr, cr_lo=138, cr_hi=175):
    ycc = cv2.cvtColor(bgr, cv2.COLOR_BGR2YCrCb)
    m = cv2.inRange(ycc, (0, cr_lo, 77), (255, cr_hi, 127))
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((9, 9), np.uint8))
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((15, 15), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(m)
    if n > 1:
        k = 1 + np.argmax(st[1:, cv2.CC_STAT_AREA])
        m = np.where(lab == k, 255, 0).astype(np.uint8)
    return m

def mask_to_grid(m, cut=CUT, height=220):
    ys, xs = np.where(m > 0)
    if len(ys) == 0:
        return np.zeros((24, 32), np.uint8)
    crop = m[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    wid = (crop > 0).sum(1)
    hw = np.percentile(wid[wid > 0], 90)
    crop = crop[:max(1, int(cut * hw))]
    ys2, xs2 = np.where(crop > 0)
    crop = crop[:, xs2.min():xs2.max() + 1]
    ch, cw = crop.shape
    s = min(height / ch, 300 / cw)
    crop = cv2.resize(crop, (max(1, int(cw * s)), max(1, int(ch * s))), interpolation=cv2.INTER_AREA)
    canvas = np.zeros((240, 320), np.uint8)
    ch, cw = crop.shape
    y0, x0 = (240 - ch) // 2, (320 - cw) // 2
    canvas[y0:y0 + ch, x0:x0 + cw] = crop
    cnt = (canvas > 127).reshape(24, 10, 32, 10).sum(axis=(1, 3))
    return (cnt > 50).astype(np.uint8)          # same 50-of-100 rule as preprocess.py

def to_grid(bgr):
    return mask_to_grid(hand_mask(bgr))
