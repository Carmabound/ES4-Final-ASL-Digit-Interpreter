#!/bin/bash
# Simulate the CNN against the Python answers.
# Run from this folder:  bash run_sim.sh
# Needs Icarus Verilog (Mac: brew install icarus-verilog)
set -e
cp ../fpga_export/*.mem .
iverilog -g2012 -o tb_cnn.vvp tb_cnn.sv cnn.sv controller.sv conv_unit.sv dense_unit.sv rom.sv ramdp.sv
vvp tb_cnn.vvp
