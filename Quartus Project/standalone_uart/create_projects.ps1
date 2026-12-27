param(
    [ValidateSet('all', 'array', 'shift_add', 'shift_add_seq', 'radix2_booth',
        'radix4_booth', 'radix4_booth_wallace', 'unrolled_restoring',
        'seq_restoring', 'seq_nonrestoring', 'serial_matrix',
        'systolic_matrix', 'systolic_matrix_custom')]
    [string]$Architecture = 'all',
    [ValidateSet(8, 16, 32, 64, 128)]
    [int]$Width = 8,
    [ValidateSet(3, 5, 7)]
    [int]$Dimension = 3,
    [string]$OutputDirectory = (Join-Path $env:USERPROFILE 'Documents/Quartus_projects/Integer_Arithmetic_IPs/standalone_uart'),
    [switch]$Compile,
    [string]$Quartus = 'C:/intelFPGA_lite/22.1std/quartus/bin64/quartus_sh.exe'
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$architectures = [ordered]@{
    array = 1
    shift_add = 2
    shift_add_seq = 3
    radix2_booth = 4
    radix4_booth = 5
    radix4_booth_wallace = 6
    unrolled_restoring = 7
    seq_restoring = 8
    seq_nonrestoring = 9
    serial_matrix = 10
    systolic_matrix = 11
    systolic_matrix_custom = 12
}

# Quartus binds unpacked matrix ports even in inactive generate branches.
# Provide all definitions; the compile-time generate elaborates one architecture.
$sources = @(
    'rtl/Interconnects/com_pkg.sv'
    'rtl/Interconnects/rx.sv'
    'rtl/Interconnects/tx.sv'
    'rtl/Interconnects/decoder_rx.sv'
    'rtl/Interconnects/uart_multiplier_top.sv'
    'rtl/Interconnects/uart_standalone_core.sv'
    'rtl/dividers/restoring_division_stage.sv'
    'rtl/dividers/seq_nonrestoring_divider.sv'
    'rtl/dividers/seq_restoring_divider.sv'
    'rtl/dividers/unrolled_restoring_divider.sv'
    'rtl/matrix/config_matrix_mult.sv'
    'rtl/matrix/systolic Array/systolic_matrix_mult_custom.sv'
    'rtl/matrix/systolic Array/systolic_matrix_mult.sv'
    'rtl/matrix/systolic Array/systolic_pe_custom.sv'
    'rtl/matrix/systolic Array/systolic_pe.sv'
    'rtl/multipliers/array/array_mult_configurable.sv'
    'rtl/multipliers/booth_wallace/booth_r4_encoder.sv'
    'rtl/multipliers/booth_wallace/FullAdder.sv'
    'rtl/multipliers/booth_wallace/radix4_booth_wallace.sv'
    'rtl/multipliers/booth_wallace/wallace_compressor_3to2.sv'
    'rtl/multipliers/booth/radix2_booth.sv'
    'rtl/multipliers/booth/radix4_booth.sv'
    'rtl/multipliers/shift_and_add/shift_and_add_multiplier_seq.sv'
    'rtl/multipliers/shift_and_add/shift_and_add_multiplier.sv'
)

$selected = if ($Architecture -eq 'all') { $architectures.Keys } else { @($Architecture) }
foreach ($name in $selected) {
    $id = $architectures[$name]
    $size = if ($id -ge 10) { $Dimension } else { $Width }
    $project = "uart_${name}_${size}"
    $directory = (New-Item -ItemType Directory -Force (Join-Path $OutputDirectory $project)).FullName
    # Match the existing DE0-Nano clock, reset and UART pin assignments.
    @"
module $project (
    input logic clk, key0_n, uart_rx,
    output logic uart_tx
);
    logic [1:0] released = 2'b00;
    always_ff @(posedge clk)
        released <= {released[0], key0_n};

    uart_multiplier_top #(.ARCHITECTURE($id), .SIZE($size)) core (
        .clk(clk), .rst(!released[1]), .uart_rx(uart_rx), .uart_tx(uart_tx)
    );
endmodule
"@ | Set-Content -Encoding ascii (Join-Path $directory "$project.sv")

    "PROJECT_REVISION = `"$project`"" | Set-Content -Encoding ascii (Join-Path $directory "$project.qpf")
    $qsf = @(
        'set_global_assignment -name FAMILY "Cyclone IV E"'
        'set_global_assignment -name DEVICE EP4CE22F17C6'
        "set_global_assignment -name TOP_LEVEL_ENTITY $project"
        'set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files'
        'set_global_assignment -name SDC_FILE clock.sdc'
        "set_global_assignment -name SYSTEMVERILOG_FILE $project.sv"
        'set_location_assignment PIN_R8 -to clk'
        'set_location_assignment PIN_J15 -to key0_n'
        'set_location_assignment PIN_A8 -to uart_rx'
        'set_location_assignment PIN_D3 -to uart_tx'
        'set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to clk'
        'set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to key0_n'
        'set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to uart_rx'
        'set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to uart_tx'
    )
    foreach ($file in $sources) {
        $path = Join-Path $root $file
        if (!(Test-Path -LiteralPath $path)) { throw "Missing source $path" }
        $relative = [IO.Path]::GetRelativePath($directory, $path).Replace('\', '/')
        $qsf += "set_global_assignment -name SYSTEMVERILOG_FILE `"$relative`""
    }
    $qsf | Set-Content -Encoding ascii (Join-Path $directory "$project.qsf")
    @('create_clock -name clk -period 20.000 [get_ports {clk}]',
      'derive_clock_uncertainty') | Set-Content -Encoding ascii (Join-Path $directory 'clock.sdc')
    Write-Output (Join-Path $directory "$project.qpf")

    if ($Compile) {
        Push-Location $directory
        try {
            & $Quartus --flow compile $project
            if ($LASTEXITCODE -ne 0) { throw "Quartus compilation failed for $project" }
        } finally {
            Pop-Location
        }
    }
}
