"""Turn the trained CNN into whole numbers and export it for the FPGA.

Usage:
    python export_fpga.py cnn_4_filters.keras

What it does:
1. Converts every weight to an 8-bit whole number (-128 to 127).
2. Runs a "golden model": the CNN using ONLY whole-number math, in exactly the
   order the FPGA will. Its accuracy is printed next to the original model's.
3. Writes memory files the SystemVerilog code loads with $readmemh/$readmemb:
     fpga_export/conv_w.mem    filter weights      (F*9 lines, 8-bit hex)
     fpga_export/conv_b.mem    filter biases       (F lines, 16-bit hex)
     fpga_export/dense_w.mem   dense weights       (10*P lines, 8-bit hex)
     fpga_export/dense_b.mem   dense biases        (10 lines, 32-bit hex)
     fpga_export/test_grids.mem  test grids, 1 bit per line (768 lines per grid)
     fpga_export/test_labels.mem expected answer per test grid (golden model's)
     fpga_export/test_pooled.mem the 660 pooled values for the first 5 test grids
                                 (for checking the filter + pooling stage alone)
     fpga_export/cnn_params.svh  sizes and the SHIFT value, for the SV code
"""
import os
import sys
import numpy as np
from sklearn.model_selection import train_test_split
from tensorflow import keras

GRID_H, GRID_W = 24, 32
N_TEST_VECTORS = 50
OUT = "fpga_export"


def quantize(w, scale):
    return np.clip(np.round(w * scale), -128, 127).astype(np.int64)


def golden_conv_pool(grid, w1, b1, shift):
    """Filters + ReLU + 2x2 max pooling with whole numbers, same loop order as the FPGA.
    Returns the pooled values flattened in Keras order: index = (row*PW + col)*F + f."""
    F = w1.shape[0]
    PH, PW = (GRID_H - 2) // 2, (GRID_W - 2) // 2          # 11, 15
    pooled = np.zeros(PH * PW * F, dtype=np.int64)
    raw_max = 0
    for f in range(F):
        for pr in range(PH):
            for pc in range(PW):
                best = 0                                    # starting at 0 = ReLU
                for dr in range(2):
                    for dc in range(2):
                        r, c = 2 * pr + dr, 2 * pc + dc
                        acc = b1[f]
                        for kr in range(3):
                            for kc in range(3):
                                if grid[r + kr, c + kc]:
                                    acc += w1[f, kr, kc]
                        best = max(best, acc)
                raw_max = max(raw_max, best)
                pooled[(pr * PW + pc) * F + f] = min(best >> shift, 255)
    return pooled, raw_max


def golden_predict(grid, w1, b1, w2, b2, shift):
    pooled, _ = golden_conv_pool(grid, w1, b1, shift)
    scores = b2 + w2 @ pooled                               # w2: (10, P)
    return int(np.argmax(scores))


def hex_lines(values, bits):
    mask = (1 << bits) - 1
    width = bits // 4
    return "\n".join(f"{int(v) & mask:0{width}x}" for v in values) + "\n"


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python export_fpga.py cnn_4_filters.keras")
    model = keras.models.load_model(sys.argv[1])
    conv = [l for l in model.layers if isinstance(l, keras.layers.Conv2D)][0]
    dense = [l for l in model.layers if isinstance(l, keras.layers.Dense)][0]
    k1, bias1 = conv.get_weights()          # k1: (3, 3, 1, F)
    k2, bias2 = dense.get_weights()         # k2: (P, 10)
    F = k1.shape[3]
    w1f = np.transpose(k1[:, :, 0, :], (2, 0, 1))   # -> (F, 3, 3)

    # Same data and same 80/20 split as compare_filters.py
    d = np.load("grids.npz")
    X, y = d["X"], d["y"]
    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.2, stratify=y, random_state=42)

    # 1. Filter weights: scale so the biggest one becomes 127
    s1 = 127 / np.abs(w1f).max()
    w1 = quantize(w1f, s1)
    b1 = np.round(bias1 * s1).astype(np.int64)

    # Pick SHIFT so pooled values fit in 0..255 (based on training grids)
    raw_max = max(golden_conv_pool(g, w1, b1, 0)[1] for g in X_train[:400])
    shift = 0
    while (raw_max >> shift) > 255:
        shift += 1

    # 2. Dense weights: scale so the biggest one becomes 127
    s_act = s1 / (2 ** shift)               # pooled value = real value * s_act
    s2 = 127 / np.abs(k2).max()
    w2 = quantize(k2.T, s2)                  # (10, P)
    b2 = np.round(bias2 * s_act * s2).astype(np.int64)

    # Compare accuracy: original (decimals) vs golden model (whole numbers)
    float_pred = model.predict(X_test[..., None].astype("float32"), verbose=0).argmax(1)
    gold_pred = np.array([golden_predict(g, w1, b1, w2, b2, shift) for g in X_test])
    print(f"Filters: {F}   SHIFT: {shift}   pooled values: {w2.shape[1]}")
    print(f"Original model accuracy:      {np.mean(float_pred == y_test):.1%}")
    print(f"Whole-number model accuracy:  {np.mean(gold_pred == y_test):.1%}")
    print(f"Answers that changed after converting: {np.mean(float_pred != gold_pred):.1%}")

    # 3. Write the files
    os.makedirs(OUT, exist_ok=True)
    P = w2.shape[1]
    open(f"{OUT}/conv_w.mem", "w").write(hex_lines(w1.reshape(-1), 8))     # f*9 + kr*3 + kc
    open(f"{OUT}/conv_b.mem", "w").write(hex_lines(b1, 16))
    open(f"{OUT}/dense_w.mem", "w").write(hex_lines(w2.reshape(-1), 8))    # k*P + i
    open(f"{OUT}/dense_b.mem", "w").write(hex_lines(b2, 32))
    tv = X_test[:N_TEST_VECTORS]
    open(f"{OUT}/test_grids.mem", "w").write(
        "\n".join(str(int(b)) for g in tv for b in g.reshape(-1)) + "\n")  # row*32 + col
    open(f"{OUT}/test_labels.mem", "w").write(hex_lines(gold_pred[:N_TEST_VECTORS], 4))
    pooled_ref = [golden_conv_pool(g, w1, b1, shift)[0] for g in tv[:5]]
    open(f"{OUT}/test_pooled.mem", "w").write(hex_lines(np.concatenate(pooled_ref), 8))
    open(f"{OUT}/cnn_params.svh", "w").write(
        f"// Generated by export_fpga.py\n"
        f"localparam int N_FILTERS = {F};\n"
        f"localparam int SHIFT     = {shift};\n"
        f"localparam int GRID_H    = {GRID_H};\n"
        f"localparam int GRID_W    = {GRID_W};\n"
        f"localparam int POOL_H    = {(GRID_H - 2) // 2};\n"
        f"localparam int POOL_W    = {(GRID_W - 2) // 2};\n"
        f"localparam int N_POOLED  = {P};\n"
        f"localparam int N_CLASSES = {w2.shape[0]};\n"
        f"localparam int N_TESTS   = {len(tv)};\n")
    print(f"Wrote memory files to {OUT}/")
