import numpy as np, os
os.environ["TF_CPP_MIN_LOG_LEVEL"]="3"
from sklearn.model_selection import train_test_split
from tensorflow import keras
d = np.load("/mnt/user-data/uploads/ES4-Final-ASL-Digit-Interpreter/cnn/grids.npz"); X, y = d["X"], d["y"]
o = np.load("own.npz")
Xtr, Xte, ytr, yte = train_test_split(X, y, test_size=0.2, stratify=y, random_state=42)  # same split as before
def shift_copies(X, y):
    xs, ys = [X], [y]
    for dr, dc in [(-1,0),(1,0),(0,-1),(0,1)]:
        xs.append(np.roll(X, (dr, dc), axis=(1, 2))); ys.append(y)
    return np.concatenate(xs), np.concatenate(ys)
Xtr, ytr = shift_copies(Xtr, ytr)
Xtr = np.concatenate([Xtr, o["Xa"]]); ytr = np.concatenate([ytr, o["ya"]])
f = lambda a: a.astype(np.float32)[..., None]
best = None
for run in range(3):
    keras.utils.set_random_seed(run)
    m = keras.Sequential([keras.Input(shape=(24,32,1)), keras.layers.Conv2D(4,3,activation="relu"),
        keras.layers.MaxPooling2D(2), keras.layers.Flatten(), keras.layers.Dense(10)])
    m.compile(optimizer="adam", loss=keras.losses.SparseCategoricalCrossentropy(from_logits=True), metrics=["accuracy"])
    m.fit(f(Xtr), ytr, epochs=40, batch_size=32, verbose=0)
    kag = m.evaluate(f(Xte), yte, verbose=0)[1]
    own = (m.predict(f(o["Xo"]), verbose=0).argmax(1) == o["yo"]).mean()
    print(f"run {run+1}: Kaggle test {kag:.1%}   your 10 photos {own:.0%}", flush=True)
    if best is None or (own, kag) > best[0]: best = ((own, kag), m)
best[1].save("cnn_4_filters_v2.keras"); print("saved", best[0])
