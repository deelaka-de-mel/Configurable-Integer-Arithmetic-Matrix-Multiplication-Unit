# Standalone UART architecture projects

The 12 independent Quartus projects in
`Documents/Quartus_projects/Integer_Arithmetic_IPs/standalone_uart` target the DE0-Nano
(Cyclone IV EP4CE22F17C6) at 50 MHz. Each project uses a single architecture
through the existing UART receiver, packet decoder and transmitter. The
default projects use 8-bit scalar operands or 3x3 signed 8-bit matrices.

| Project directory prefix | Architecture | ESP32 sketch |
| --- | --- | --- |
| uart_array | Configurable-width array multiplier | multiplier |
| uart_shift_add | Combinational shift-and-add | multiplier |
| uart_shift_add_seq | Sequential shift-and-add | multiplier |
| uart_radix2_booth | Radix-2 Booth | multiplier |
| uart_radix4_booth | Radix-4 Booth | multiplier |
| uart_radix4_booth_wallace | Radix-4 Booth-Wallace | multiplier |
| uart_unrolled_restoring | Unrolled restoring divider | divider |
| uart_seq_restoring | Sequential restoring divider | divider |
| uart_seq_nonrestoring | Sequential non-restoring divider | divider |
| uart_serial_matrix | Sequential matrix multiplier with radix-2 Booth | matrix |
| uart_systolic_matrix | Standard systolic array | matrix |
| uart_systolic_matrix_custom | Booth-Wallace systolic array | matrix |

## Compile and program

1. Open the desired project's `.qpf` in Quartus and start compilation.
2. Confirm the design fits and meets the 50 MHz timing constraint.
3. In Quartus Programmer, select USB-Blaster and program
   `output_files/<project>.sof`.
4. Upload the existing [multiplier](../../esp32/uart_multiplier_client/uart_multiplier_client.ino),
   [divider](../../esp32/uart_divider_client/uart_divider_client.ino) or
   [matrix](../../esp32/uart_matrix_client/uart_matrix_client.ino) sketch.
5. Set Serial Monitor to 115200 baud and Newline or Both NL & CR.
   Enter the width or dimension in the project name, then operands.
   With `uart_radix4_booth_wallace_8`, enter 8, 255 and 165.
   The ESP32 should display 42075 (0xA45B).
6. Program another project's SOF to test that architecture using the same sketch
   for the corresponding operation.

## Connections

The existing ESP32 sketches use UART1 at 9600 baud, 8-N-1.

| ESP32 | DE0-Nano |
| --- | --- |
| GPIO17 (TX) | uart_rx, PIN_A8 |
| GPIO16 (RX) | uart_tx, PIN_D3 |
| GND | GND |

The FPGA clock is PIN_R8 and KEY0 (PIN_J15) is an active-low reset.
All four FPGA signals use 3.3-V LVTTL.

## Generate different sizes

Run from the repository root using PowerShell 7.

```powershell
& './Quartus Project/standalone_uart/create_projects.ps1' -Architecture radix4_booth_wallace -Width 16
& './Quartus Project/standalone_uart/create_projects.ps1' -Architecture systolic_matrix_custom -Dimension 5
& './Quartus Project/standalone_uart/create_projects.ps1' -Width 32 -Dimension 7
```

Supported scalar widths are 8, 16, 32, 64 and 128; matrix dimensions are 3,
5 and 7. Use `-Compile` to compile from the script and `-Quartus` to change the
Quartus executable. The default output folder is in the existing Quartus
workspace because Quartus rejects the ampersand in the GitHub repository path.
Use `-OutputDirectory` to choose another Quartus-compatible directory.

Larger designs may exceed the FPGA resources or miss 50 MHz.
Check the fit and timing reports before programming.

## UART protocol

- Multiply: `A5 01 width A B`, followed by the full double-width unsigned product.
- Divide: `A5 02 width A B`, followed by quotient and remainder, each the operand width.
- Matrix: `A5 03 dimension A B`, followed by signed 24-bit result entries in row-major order.

Scalar and response bytes are little-endian. Matrix inputs are signed 8-bit
entries in row-major order. Send one request and wait for the response.
Requests with mismatched operation or size are ignored and the ESP32 reports
a timeout. Scalar Booth cores use zero-extended operands to match the full
unsigned range of the other multiplier sketches.

The fixed designs use a start pulse, wait for the architecture's done signal
or register a combinational result, and serialize the result. UART round-trip
time includes transmission, so measure FPGA cycle latency or Quartus timing
separately for datapath benchmarking.

The UART testbench `testbench/uart_multiplier_tb.sv` accepts
`ARCHITECTURE` and `SIZE` simulator parameters. Architecture IDs follow
the table order (1 through 12), while ID 0 exercises the configurable top.
All twelve default projects passed Questa UART simulation and Quartus
analysis and elaboration.
