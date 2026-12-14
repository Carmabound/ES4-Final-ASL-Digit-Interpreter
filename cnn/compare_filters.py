"""Train the CNN with 2, 4 and 8 filters and compare test accuracy.

Run after capture.py. Prints a table and recommends the smallest number of
filters within 2% of the best, then saves that model for the FPGA export step.
"""
import os
import glob
import numpy as np
import cv2
from sklearn.model_selection import train_test_split
from tensorflow import keras
from preprocess import to_grid, GRID_W, GRID_H

FILTER_OPTIONS = [2, 4, 8]  # what we are comparing
RUNS = 3                    # train each option 3 times and average (results vary a bit)
EPOCHS = 40
TOLERANCE = 0.02            # "within 2% of the best"
SIGNS = "0123456789"   # digits 0-9


def load_data():
    # If convert_dataset.py has been run, use its grids (0-9 dataset)
    if os.path.exists("grids.npz"):
        d = np.load("grids.npz")
        return d["X"].astype(np.float32)[..., np.newaxis], d["y"]
    # Otherwise use your own webcam photos in data/0 ... data/9
    X, y = [], []
    for label, sign in enumerate(SIGNS):
        paths = glob.glob(os.path.join("data", sign, "*.png"))
        if len(paths) < 50:
            print(f"Warning: only {len(paths)} photos for sign {sign}. Aim for 150.")
        for p in paths:
            X.append(to_grid(cv2.imread(p)))
            y.append(label)               # folder "0" -> label 0, ..., "9" -> label 9
    X = np.array(X, dtype=np.float32)[..., np.newaxis]   # shape (N, 24, 32, 1)
    return X, np.array(y)


def shift_copies(X, y):
    """Add copies of each training grid moved 1 square up/down/left/right,
    so the CNN learns that a slightly moved hand is the same sign."""
    xs, ys = [X], [y]
    for dr, dc in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
        xs.append(np.roll(X, (dr, dc), axis=(1, 2)))
        ys.append(y)
    return np.concatenate(xs), np.concatenate(ys)


def build_model(n_filters):
    model = keras.Sequential([
        keras.Input(shape=(GRID_H, GRID_W, 1)),
        keras.layers.Conv2D(n_filters, 3, activation="relu"),
        keras.layers.MaxPooling2D(2),
        keras.layers.Flatten(),
        keras.layers.Dense(len(SIGNS)),
    ])
    model.compile(optimizer="adam",
                  loss=keras.losses.SparseCategoricalCrossentropy(from_logits=True),
                  metrics=["accuracy"])
    return model


def fpga_cost(n_filters):
    pooled = ((GRID_H - 2) // 2) * ((GRID_W - 2) // 2) * n_filters   # 11 * 15 * n
    weights = n_filters * 9 + n_filters + pooled * len(SIGNS) + len(SIGNS)
    return weights, weights * 8 / 1000   # count, kbit at 8 bits each


X, y = load_data()
print(f"Loaded {len(X)} photos")
# Same 80/20 split for every option, so the comparison is fair
X_train, X_test, y_train, y_test = train_test_split(
    X, y, test_size=0.2, stratify=y, random_state=42)
X_train, y_train = shift_copies(X_train, y_train)

results, best_models = {}, {}
for n in FILTER_OPTIONS:
    accs, best_acc = [], -1
    for run in range(RUNS):
        keras.utils.set_random_seed(run)
        model = build_model(n)
        model.fit(X_train, y_train, epochs=EPOCHS, batch_size=32, verbose=0)
        acc = model.evaluate(X_test, y_test, verbose=0)[1]
        accs.append(acc)
        if acc > best_acc:
            best_acc, best_models[n] = acc, model
        print(f"{n} filters, run {run + 1}: {acc:.1%}")
    results[n] = accs

print("\nFilters | Avg accuracy | Worst | Best  | Weights | Memory")
for n in FILTER_OPTIONS:
    a = results[n]
    w, kbit = fpga_cost(n)
    print(f"{n:7d} | {np.mean(a):11.1%} | {min(a):5.1%} | {max(a):5.1%} | {w:7d} | {kbit:.1f} kbit")

top = max(np.mean(results[n]) for n in FILTER_OPTIONS)
choice = min(n for n in FILTER_OPTIONS if np.mean(results[n]) >= top - TOLERANCE)
print(f"\nRecommendation: {choice} filters "
      f"({np.mean(results[choice]):.1%} vs best {top:.1%})")
best_models[choice].save(f"cnn_{choice}_filters.keras")
print(f"Saved cnn_{choice}_filters.keras for the FPGA export step")

# Which digits get mixed up? Rows = the real digit, columns = what the CNN said.
from sklearn.metrics import confusion_matrix
pred = best_models[choice].predict(X_test, verbose=0).argmax(axis=1)
cm = confusion_matrix(y_test, pred, labels=range(len(SIGNS)))
print("\nConfusion table (rows = real digit, columns = CNN's answer)")
print("     " + " ".join(f"{s:>4}" for s in SIGNS))
for i, s in enumerate(SIGNS):
    print(f"{s:>4} " + " ".join(f"{v:4d}" for v in cm[i]) + f"   {cm[i, i] / max(cm[i].sum(), 1):.0%} right")
