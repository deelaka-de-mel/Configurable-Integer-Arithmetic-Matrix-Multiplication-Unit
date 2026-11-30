# Change log

## Quartus memory incident and safeguards

| File | Change |
| --- | --- |
| benchmark/windows_guard.py | Adds Windows Job Object containment, aggregate commit enforcement, process-tree and system monitoring, and a machine-wide lock. |
| benchmark/run.py | Runs map, fit and STA serially, checkpoints each stage, verifies project files on resume, and requires approval for wide combinational STA. |
| benchmark/timing_summary.tcl | Restricts TimeQuest to a single setup corner and clock summaries. |
| benchmark/test_windows_guard.py | Tests containment and simulated memory thresholds with harmless workloads, and tests checkpoint/approval behavior without launching Quartus. |
| benchmark/guard-test-evidence.zip | Preserves the successful guard self-test telemetry. |
| benchmark/collect.py | Collects timing separately from fit, includes guard evidence, and classifies the legacy 64-bit STA incident as resource-limited. |
| benchmark/SAFETY.md | Documents the incident, memory thresholds, recovery rules, and safe reproduction commands. |
| benchmark/results.csv and benchmark/evidence.zip | Consolidate the measured results and logs available after the incident. |

## Project completion work in progress

| File | Change |
| --- | --- |
| rtl/dividers/seq_restoring_divider.sv | Moves AQ before its first use for Questa compatibility. |
| rtl/dividers/restoring_division_stage.sv | Adds a reusable combinational restoring stage. |
| rtl/dividers/unrolled_restoring_divider.sv | Connects configurable stages and provides unsigned quotient and remainder. |
| rtl/dividers/seq_nonrestoring_divider.sv | Adds the secondary unsigned iterative divider. |
| rtl/multipliers/shift_and_add/shift_and_add_multiplier_seq.sv | Completes conditional accumulation, reset, iteration counting and completion. |
| rtl/multipliers/booth/radix4_booth.sv | Fixes signed partial-product overflow and internal width padding. |
| rtl/matrix/config_matrix_mult.sv | Fixes store ordering, signed accumulation, and result and index widths. |
| rtl/matrix/systolic Array/systolic_pe_custom.sv | Adds a PE using the signed combinational Booth–Wallace core. |
| rtl/matrix/systolic Array/systolic_matrix_mult_custom.sv | Adds the separately compiled custom-PE grid. |
| testbench/scalar_arithmetic_tb.sv | Adds width-parameterized arithmetic, latency and reset checks. |
| testbench/matrix_arithmetic_tb.sv | Adds matrix reference checks and validates systolic MAC counts and scheduling. |
| benchmark/registered_unrolled_divider.sv | Registers the combinational divider’s measurement boundary. |
| benchmark/simulate.py | Runs explicit-source Questa test cases and saves per-case results. |
| report/project-audit.md | Records original modules, defects and experiment scope. |
| report/main.tex | Continues the existing LaTeX source from the prior task. The expanded project measurements have yet to be incorporated into this draft. |

## Restricted follow-up benchmarks

| File | Change |
| --- | --- |
| benchmark/run.py | Blocks unrolled_64 timing outright and records per-stage wall time and both memory peaks. |
| benchmark/test_windows_guard.py | Verifies the permanent exclusion separately from the normal wide STA approval gate. |
| benchmark/simulate.py | Runs remaining Questa cases serially under the same memory guard and preserves completed cases. |
| benchmark/collect.py | Supports multiple verification roots and exports guarded stage telemetry separately. |
| benchmark/SAFETY.md | Records the read-only default TimeQuest review and the 8-bit validation. |
| benchmark/restricted-results.csv, benchmark/restricted-stages.csv, benchmark/restricted-evidence.zip | Record the restricted follow-up without replacing the earlier dataset or evidence archive. |
| report/refresh.py, report/main.tex, report/main.pdf | Refresh the existing report from the restricted snapshot and preserve measurement provenance and limitations. |

## Module-level testbench coverage

| File | Change |
| --- | --- |
| testbench/adders_unit_tb.sv | Adds exhaustive one-bit and reset/timing-aware serial adder tests. |
| testbench/multiplier_units_tb.sv | Adds fixed-array, Booth encoder, compressor, and draft multiplier checks. |
| testbench/divider_units_tb.sv | Adds independent restoring-stage and registered-divider pipeline tests. |
| testbench/systolic_pe_unit_tb.sv | Checks both processing elements for forwarding, valid gating, full signed MAC and reset/clear. |
| testbench/spi_units_tb.sv | Adds receiver and wrapper benches for the current SPI interfaces. |
| benchmark/module_tests.py | Adds explicit per-module Questa source lists and records results under the existing guard. |
| benchmark/simulate.py | Shares the guarded Questa launcher between unit and arithmetic suites. |
| testbench/README.md | Maps all RTL sources to existing or new benches and documents commands and draft limitations. |
