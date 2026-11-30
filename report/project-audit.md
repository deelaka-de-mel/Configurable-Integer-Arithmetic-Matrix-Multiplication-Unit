# Project audit

The baseline was Git revision ef0e5a8. The review covered all tracked RTL, the three existing testbenches, repository documentation and attributes, the separate Advanced_ALU Quartus project, its saved reports, and the earlier benchmark archive. The repository initially had no LaTeX file. The existing report was recovered from the previous task and continued in [report/main.tex](main.tex).

## Arithmetic and supporting RTL

| Source | Finding and disposition |
| --- | --- |
| Configurable array and combinational shift-and-add | Complete unsigned datapaths with double-width results. Included in the configurable comparison. |
| Fixed array multiplier | Hand-wired for four bits despite exposing a width parameter. Historical prototype outside the configurable comparison. |
| Sequential shift-and-add | Accumulator update, reset and completion pulse were absent. Complete those paths and derive the counter size from the width. |
| Radix-2 Booth | Signed, full-width iterative core. Its iteration counter covers all required widths, including the unsigned adapter bit. Host holds operands stable through the transaction. |
| Radix-4 Booth | The original partial-product width cannot represent negated twice-minimum. The final odd-width window also needs sign extension. Widen the upper accumulator and partial products and sign-pad the internal multiplier width. |
| Booth–Wallace, encoder and compressor | Even-width signed radix-4 windows. The correction row provides the increment for the complemented rows. Carry-save reduction preserves two final rows. The two identical FullAdder module definitions are separate compilation choices. |
| Booth-encoded array and standalone combinational radix-4 | Incomplete prototypes. The former lacks a result driver, and the latter lacks a declared width and result datapath. The six complete candidates cover the comparison. |
| Sequential restoring divider | Questa rejects the AQ declaration after first use. Move its declaration and retain its original state machine and divide-by-zero behavior. |
| Half adder, full adders and bit-serial adder | Supporting gates and a one-operation-per-reset serial adder. The serial adder intentionally remains in DONE until reset. |
| SPI receiver and three wrappers | Separate experimental interface RTL. The receiver has parameter syntax and fixed slices, the first wrapper uses an obsolete receiver name, and the third has an invalid literal, missing semicolon and incomplete transmit framing. They are outside the arithmetic dependencies. |

## Matrix RTL

| Source | Finding and disposition |
| --- | --- |
| Sequential matrix multiplier | The FSM advanced output indices during the final accumulation before storage. A wider unsigned port connection zero-filled negative Booth products. The result was only one product wide. Preserve the FSM and Booth core, store before advancing indices, and use full-width signed products and accumulation. |
| Systolic controller | The generated grid propagates A horizontally and B vertically. The feeder staggers operands by row and column. The host holds operands stable through completion. Simulation checks the 3N−2 schedule and verifies each PE's MAC count. |
| Baseline systolic PE | Its multiplication operator can infer embedded multipliers. Preserve it as the experimental baseline. The custom variant uses the repository's Booth–Wallace core with the same validity and single-cycle scheduling. |

The reviewed mandatory datapaths use single procedural writers for FSM state and default their combinational outputs where applicable. The incomplete prototypes are excluded through explicit source lists.

## Prior measurements and coverage

- Advanced_ALU targets Cyclone IV E EP4CE22F17C6 with Quartus Prime Lite 22.1std.0 build 915. Its saved top was radix4_booth. The legacy bare-core fit had 1,521 LEs and 512 virtual pins and uses a different measurement boundary.
- The historical unsigned shift-and-add testbench prints three 4-bit examples. The original radix-2 bench reported 62 passing checks. The original radix-4 bench reported 11 failures out of 294, all involving the minimum multiplicand.
- This comparison reuses previous observations only when the wrapper and HDL source contents match. Changed RTL receives new measurements and the current verification suite tracks passes independently.
- Scalar comparisons use unsigned ports with sign-compatible Booth adapters. Native signed Booth arithmetic is verified separately. No signed divider interface is required by the project’s existing unsigned designs or stated deliverables.
