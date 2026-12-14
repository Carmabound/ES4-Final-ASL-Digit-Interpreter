# ES 4 Final Project: ASL Digit Reader (CNN on FPGA)

A camera captures a hand signing a digit (0 to 9). The FPGA turns the photo into a
32 x 24 black-and-white grid, runs a small CNN on it, and shows the digit on a VGA monitor.

This folder holds the **laptop side**: training the CNN in Python and exporting its
weights as memory files for the SystemVerilog code.

## Results so far

| Filters | Test accuracy | FPGA memory |
|---|---|---|
| 2 | 95.8% | 26.6 kbit |
| **4 (chosen)** | **97.6%** | **53.2 kbit** |
| 8 | 98.6% | 106.3 kbit |

After converting to 8-bit whole numbers, the 4-filter CNN still scores 98.6%.
Full output, including which digits get confused: `training_results.txt`.

## The CNN

```
32 x 24 grid -> 4 filters (3 x 3) + ReLU -> 2 x 2 max pooling (660 values) -> dense layer -> 10 scores -> highest wins
```

36 filter weights + 4 biases + 6,600 dense weights + 10 biases = 6,650 numbers (53 kbit at 8 bits).

## Files

| File | What it does |
|---|---|
| `preprocess.py` | Turns one photo into the 32 x 24 grid. The FPGA must do exactly the same steps |
| `capture.py` | Collects your own training photos with a webcam (keys 0 to 9 save a photo) |
| `convert_dataset.py` | Converts the Kaggle dataset into grids (`grids.npz`) and a preview (`grid_preview.png`) |
| `compare_filters.py` | Trains the CNN with 2, 4 and 8 filters, compares them, saves the best model |
| `export_fpga.py` | Converts the model to 8-bit whole numbers, checks accuracy, writes `fpga_export/` |
| `grids.npz` | The 5,000 converted grids, so you can train without downloading the dataset |
| `cnn_4_filters.keras` | The trained model |
| `fpga_export/` | Memory files for the SystemVerilog code (see below) |

## FPGA files (`fpga_export/`)

| File | Contents | Order |
|---|---|---|
| `conv_w.mem` | 36 filter weights, 8-bit signed hex | `f*9 + row*3 + col` |
| `conv_b.mem` | 4 filter biases, 16-bit signed hex | `f` |
| `dense_w.mem` | 6,600 dense weights, 8-bit signed hex | `digit*660 + i` |
| `dense_b.mem` | 10 dense biases, 32-bit signed hex | `digit` |
| `cnn_params.svh` | Sizes and `SHIFT` for the SV code | |
| `test_grids.mem` | 50 test grids, 1 bit per line, 768 lines each | `test*768 + row*32 + col` |
| `test_labels.mem` | Correct answer for each test grid (from the whole-number model) | `test` |

The 660 pooled values are ordered `(pool_row*15 + pool_col)*4 + filter`. The SV code
must store them in this order, or the dense weights won't line up.

## Setup (once)

Needs Python 3.12 (TensorFlow may not support newer versions yet).

```
python3.12 -m venv venv
source venv/bin/activate
pip install tensorflow opencv-python scikit-learn
```

Each new Terminal: `source venv/bin/activate`

## Running it

```
python compare_filters.py                     # train and compare (uses grids.npz)
python export_fpga.py cnn_4_filters.keras     # whole numbers + FPGA files
```

To rebuild `grids.npz` from the photos, download the dataset from
https://www.kaggle.com/datasets/rayeed045/american-sign-language-digit-dataset,
unzip it into this folder, then run:

```
python convert_dataset.py "American Sign Language Digits Dataset"
```
## Credits

Training data: "American Sign Language Digit Dataset" by rayeed045, Kaggle.
https://www.kaggle.com/datasets/rayeed045/american-sign-language-digit-dataset
License: [copy it from the Kaggle page]
grids.npz is derived from this dataset.
