# ccp_all: version that compiled on my machine

This is the folder I successfully compiled on my machine.
If the other folders in this repository fail at synthesis, start from this one.

## Environment

- Vivado version: TO BE FILLED IN
- Target FPGA (part): TO BE FILLED IN
- Top module: `falcon_sign` (to be checked)

## Command-line synthesis

The commands below are a typical example. They have not been tested on this folder;
check them and replace them with the ones actually used if they differ.

Create a `build.tcl` file in this folder:

```tcl
set part [lindex $argv 0]
read_verilog [glob *.v]
synth_design -top falcon_sign -part $part
report_utilization -file utilization.rpt
write_checkpoint -force falcon_sign_synth.dcp
```

Then, in the "Vivado Tcl Shell" or any terminal where `vivado` is available:

```
cd C:\Ccpvf\vivado\ccp_all
vivado -mode batch -source build.tcl -tclargs FPGA_PART_NAME
```

Notes:

- The script assumes that all `.v` files are directly in this folder,
  with no testbench among them.
- The `gmc.hex` file (twiddle ROM) must be accessible during synthesis.
  In the repository, it is located in `syn/`.
