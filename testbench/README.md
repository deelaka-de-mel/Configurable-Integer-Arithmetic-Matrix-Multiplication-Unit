# Module-level verification

The arithmetic sweeps and unit tests share the same Windows guard. Each Questa process is created inside a 6 GiB Job Object and runs under the same lock as Quartus. A simulation launch requires at least 4 GB of available physical RAM. During a run, telemetry is sampled once per second. The guard stops the tree below 3 GB of available RAM or above 75% of system commit, and warns above 65%. The unit runner also limits each tool stage to 60 seconds. A case directory preserves the exact compile and run commands, memory telemetry and result. Existing case directories are skipped.

## Arithmetic sweeps

The scalar and matrix benches in this table already cover the architectures at all project widths and matrix sizes. They compile the actual RTL behind a generated bench wrapper. Run one case at a time or use the existing full sweep. The earlier consolidated results and evidence remain in the benchmark directory.

| RTL module | Questa testbench | Case IDs |
| --- | --- | --- |
| array_mult_configurable | scalar_arithmetic_tb | array_8, array_16, array_32, array_64, array_128 |
| shift_and_add_multiplier | scalar_arithmetic_tb | comb_shift_8 through comb_shift_128 |
| shift_and_add_multiplier_seq | scalar_arithmetic_tb | seq_shift_8 through seq_shift_128 |
| radix2_booth | scalar_arithmetic_tb | booth2_8 through booth2_128, plus _signed variants |
| radix4_booth | scalar_arithmetic_tb | booth4_8 through booth4_128, plus _signed variants |
| radix4_booth_wallace | scalar_arithmetic_tb | wallace_8 through wallace_128, plus _signed variants |
| seq_restoring_divider | scalar_arithmetic_tb | divider_8 through divider_128 |
| unrolled_restoring_divider | scalar_arithmetic_tb | unrolled_8 through unrolled_128 |
| seq_nonrestoring_divider | scalar_arithmetic_tb | nonrestoring_8 through nonrestoring_128 |
| config_matrix_mult | matrix_arithmetic_tb | matrix_seq_3, matrix_seq_5, matrix_seq_7 |
| systolic_matrix_mult | matrix_arithmetic_tb | matrix_sys_3, matrix_sys_5, matrix_sys_7 |
| systolic_matrix_mult_custom | matrix_arithmetic_tb | matrix_custom_3, matrix_custom_5, matrix_custom_7 |

## Added unit cases

| RTL module | Case IDs | What the bench asserts |
| --- | --- | --- |
| HalfAdder | half_adder | Four input combinations against an addition reference |
| FullAdder, both source copies | full_adder, full_adder_wallace | All eight combinations in separate Questa libraries |
| bit_serial_adder | bit_serial_adder_4, bit_serial_adder_16 | Carry, reset, result retention, and exact done timing |
| array_mult | fixed_array | All 256 operand pairs for the hand-wired 4-bit design |
| booth_r4_encoder | booth_encoder | All eight recoding windows |
| wallace_compressor_3to2 | wallace_compressor | Every triple of 4-bit rows, carry alignment and sum conservation |
| restoring_division_stage | restoring_stage | Every reachable 4-bit partial remainder and quotient input for each divisor, including zero |
| registered_unrolled_divider | registered_unrolled | Consecutive distinct requests, one-cycle latency, gaps and reset cancellation |
| systolic_pe | systolic_pe | Signed MAC, data forwarding, valid bubbles and accumulator clear |
| systolic_pe_custom | systolic_pe_custom, systolic_pe_custom_odd | The same PE checks at an even and an odd element width |
| booth_encoded_array_mult | booth_array_draft | Product reference checks. The current source leaves its result undriven. |
| radix4_booth_comb | booth_comb_draft | Signed product reference checks. The current source lacks an N declaration and a complete datapath. |
| spi_slave_rx | spi_receiver | Byte order, receive-valid timing and cancellation on chip-select. The receiver has a parameter syntax error. |
| spi_slave_top1 | spi_top1 | Single-byte LED output. The required spi_slave implementation is missing from the repository. |
| spi_slave_top2 | spi_top2 | Signed product on the low-byte LEDs. The receiver dependency has a syntax error. |
| spi_slave_top3 | spi_top3 | LED product and MISO reset. The wrapper has transmit-shifter syntax errors and shares the receiver blocker. |

A draft reports a blocker only when the simulator emits the known diagnostic. An unexpected diagnostic or assertion failure is reported as a failure. The SPI top3 bench leaves transmit-data framing unspecified until the RTL defines it.

## Questa commands

From the repository root with the configured Questa installation:

    python -B benchmark/module_tests.py --list
    python -B benchmark/module_tests.py --output C:/path/to/module-runs
    python -B benchmark/module_tests.py --output C:/path/to/focused-runs half_adder restoring_stage
    python -B benchmark/simulate.py --output C:/path/to/scalar-runs divider_16 booth4_16_signed
    python -B benchmark/simulate.py --output C:/path/to/matrix-runs matrix_custom_3

Set QUESTA_BIN to the directory containing vlib.exe, vlog.exe and vsim.exe if the default installation differs. For an individual run, open its vlog.log for the exact source list and vsim.log for the top, elaboration parameters and UNIT_RESULT or RESULT marker. To inspect a waveform, load that same testbench top in Questa. Add clk, start and done for transaction latency, or the interface signals listed in the bench for combinational or SPI checks.
