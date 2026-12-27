# Configurable Integer Arithmetic & Matrix Multiplication Unit

This FPGA project explores integer multiplication and division at 8, 16, 32, 64, and 128 bits, and square matrix multiplication at sizes 3×3, 5×5, and 7×7. An ESP32 was used to transmit the configurable inputs to the FPGA.

## Integer multiplication

- **Configurable array** uses a grid of adders to sum partial products combinationally.
- **Combinational shift-and-add** sums shifted copies of the multiplicand in a single combinational path.
- **Sequential shift-and-add** reuses an adder to process one multiplier bit per cycle.
- **Sequential radix-2 Booth** uses adjacent bits to select addition, subtraction, or no operation.
- **Sequential radix-4 Booth** processes two multiplier bits per iteration using overlapping three-bit groups.
- **Combinational Booth–Wallace** generates radix-4 Booth partial products and compresses them in a Wallace tree before the final addition.

## Integer division

- **Sequential restoring** restores the partial remainder when a trial subtraction produces a negative result.
- **Unrolled restoring** implements all restoring iterations in a combinational chain.
- **Sequential non-restoring** uses the sign of the partial remainder to choose addition or subtraction on the next iteration.

## Matrix multiplication

- **Sequential** reuses one radix-2 Booth multiplier to compute each output dot product in turn.
- **Systolic with inferred DSPs** assigns one processing element to each output entry. Operands move right and down through the array, and each element accumulates products using an FPGA DSP multiplier.
- **Systolic with custom Booth–Wallace multipliers** uses the same operand schedule with a combinational Booth–Wallace multiplier in each processing element.
