#!/bin/bash
# Simulate cnn.sv against the Python golden model.
# Run from this folder:  bash run_sim.sh
# Needs Icarus Verilog (Mac: brew install icarus-verilog)
set -e
cp ../fpga_export/*.mem ../fpga_export/cnn_params.svh .
iverilog -g2012 -o tb_cnn.vvp tb_cnn.sv cnn.sv
vvp tb_cnn.vvp
