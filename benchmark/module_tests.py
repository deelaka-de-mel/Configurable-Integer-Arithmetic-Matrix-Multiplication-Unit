"""Run individually isolated unit tests for RTL outside the arithmetic sweeps."""
import argparse
import json
from dataclasses import dataclass
from pathlib import Path
import re

from run import ROOT, RTL, wallace_sources
from simulate import QUESTA, run_questa

TESTBENCH = ROOT.parent / 'testbench'
WALLACE = tuple(wallace_sources())
ARRAY = RTL / 'multipliers/array'
ADDERS = RTL / 'adders'
DIVIDERS = RTL / 'dividers'
SPI = RTL / 'interfaces/spi'
PE = RTL / 'matrix/systolic Array'
SUCCESS = re.compile(r'^#\s*UNIT_RESULT checks=([1-9]\d*)\s*$', re.M)


@dataclass(frozen=True)
class Case:
    top: str
    bench: str
    sources: tuple[Path, ...]
    defines: tuple[str, ...] = ()
    params: tuple[str, ...] = ()
    blocker: str = ''


CASES = {
    'half_adder': Case('half_adder_tb','adders_unit_tb.sv',(ADDERS/'HalfAdder.sv',)),
    'full_adder': Case('full_adder_tb','adders_unit_tb.sv',(ADDERS/'FullAdder.sv',)),
    'full_adder_wallace': Case('full_adder_tb','adders_unit_tb.sv',
                              (RTL/'multipliers/booth_wallace/FullAdder.sv',)),
    'bit_serial_adder_4': Case('bit_serial_adder_tb','adders_unit_tb.sv',
                               (ADDERS/'bit_serial_adder.sv',)),
    'bit_serial_adder_16': Case('bit_serial_adder_tb','adders_unit_tb.sv',
                                (ADDERS/'bit_serial_adder.sv',),params=('-gN=16',)),
    'fixed_array': Case('array_product_tb','multiplier_units_tb.sv',
                        (ARRAY/'array_mult.sv', ADDERS/'FullAdder.sv')),
    'booth_encoder': Case('booth_encoder_tb','multiplier_units_tb.sv',
                           (RTL/'multipliers/booth_wallace/booth_r4_encoder.sv',)),
    'wallace_compressor': Case('wallace_compressor_tb','multiplier_units_tb.sv',
                               (RTL/'multipliers/booth_wallace/wallace_compressor_3to2.sv',
                                RTL/'multipliers/booth_wallace/FullAdder.sv')),
    'restoring_stage': Case('restoring_division_stage_tb','divider_units_tb.sv',
                             (DIVIDERS/'restoring_division_stage.sv',)),
    'registered_unrolled': Case('registered_unrolled_divider_tb','divider_units_tb.sv',
                                 (ROOT/'registered_unrolled_divider.sv',
                                  DIVIDERS/'unrolled_restoring_divider.sv',
                                  DIVIDERS/'restoring_division_stage.sv')),
    'systolic_pe': Case('systolic_pe_unit_tb','systolic_pe_unit_tb.sv',(PE/'systolic_pe.sv',)),
    'systolic_pe_custom': Case('systolic_pe_unit_tb','systolic_pe_unit_tb.sv',
                              (PE/'systolic_pe_custom.sv', *WALLACE), ('+define+USE_CUSTOM_PE',)),
    'systolic_pe_custom_odd': Case('systolic_pe_unit_tb','systolic_pe_unit_tb.sv',
                                  (PE/'systolic_pe_custom.sv', *WALLACE),
                                  ('+define+USE_CUSTOM_PE',), ('-gW=7',)),
    'booth_array_draft': Case('array_product_tb','multiplier_units_tb.sv',
                              (ARRAY/'booth_encoded_array_mult.sv',), ('+define+BOOTH_ARRAY_DRAFT',),
                              blocker=r'expected=[\da-f]+ got=[xz]+\b'),
    'booth_comb_draft': Case('array_product_tb','multiplier_units_tb.sv',
                             (RTL/'multipliers/booth/radix4_booth_comb.sv',),
                             ('+define+BOOTH_COMB_DRAFT',), ('-gSIGNED_MODE=1',),
                             r'radix4_booth_comb\.sv.*(?:undefined|undeclared|unknown).*?\bN\b'),
    'spi_receiver': Case('spi_receiver_tb','spi_units_tb.sv',(SPI/'spi_slave_rx.sv',),
                         blocker=r'spi_slave_rx\.sv.*(?:syntax error|unexpected)'),
    'spi_top1': Case('spi_top_unit_tb','spi_units_tb.sv',(SPI/'spi_slave_top1.sv',),
                     ('+define+SPI_TOP1',),
                     blocker=r'''(?:Instantiation of ['"]spi_slave['"] failed|(?:module|design unit)\s+['"]spi_slave['"].*(?:not found|not defined))'''),
    'spi_top2': Case('spi_top_unit_tb','spi_units_tb.sv',
                     (SPI/'spi_slave_top2.sv',SPI/'spi_slave_rx.sv',*WALLACE),
                     blocker=r'spi_slave_rx\.sv.*(?:syntax error|unexpected)'),
    'spi_top3': Case('spi_top_unit_tb','spi_units_tb.sv',
                     (SPI/'spi_slave_top3.sv',SPI/'spi_slave_rx.sv',*WALLACE),
                     ('+define+SPI_TOP3',),
                     blocker=r'spi_slave_(?:rx|top3)\.sv.*(?:syntax error|unexpected|illegal)'),
}


def outcome(case, stage, status, detail, transcript):
    if status not in ('passed', 'failed'):
        return {'status': status, 'stage': stage, 'detail': detail}
    # Questa can return zero after a testbench fatal when quit is driven by Tcl.
    failure = re.search(r'\*\*\s+(?:Fatal|Error)(?:\s+\(suppressible\))?:', transcript)
    result = SUCCESS.search(transcript)
    if status == 'passed' and result and not failure:
        return {'status': 'passed', 'stage': stage, 'checks': int(result[1])}
    if stage in ('vlog','vsim') and case.blocker:
        known = re.search(case.blocker,transcript,re.I)
        if known:
            return {'status': 'blocked by RTL', 'stage': stage, 'detail': known[0].strip()}
    return {'status': 'failed', 'stage': stage, 'detail': detail or 'No clean UNIT_RESULT marker'}


def run_case(output, name, case):
    folder = output / name
    journal = folder / 'result.json'
    if folder.exists():
        if journal.is_file():
            return json.loads(journal.read_text())
        return {'status': 'interrupted', 'detail': 'Existing case directory preserved'}

    folder.mkdir(parents=True)
    stage, status, detail = run_questa(folder, (*case.sources, TESTBENCH/case.bench),
                                       case.top, case.defines, case.params, timeout=60)
    log = folder / f'{stage}.log'
    result = outcome(case, stage, status, detail, log.read_text(errors='replace'))
    with journal.open('x') as stream:
        json.dump(result,stream,indent=2)
        stream.write('\n')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, help='Fresh or existing directory for per-case results.')
    parser.add_argument('--list', action='store_true', help='Show case IDs and testbench tops without launching Questa.')
    parser.add_argument('cases', nargs='*', metavar='CASE')
    args = parser.parse_args()
    if args.list:
        for name,case in CASES.items():
            print(f'{name:<26} {case.top}')
        return 0
    if not args.output:
        parser.error('--output is required when running tests.')
    if invalid := set(args.cases)-CASES.keys():
        parser.error(f'Unknown case(s): {", ".join(sorted(invalid))}')
    if not all((QUESTA/f'{stage}.exe').is_file() for stage in ('vlib','vlog','vsim')):
        parser.error('Set QUESTA_BIN to the directory containing vlib.exe, vlog.exe and vsim.exe.')

    from windows_guard import WARN_COMMIT, active_quartus, pressure, quartus_lock, system_memory

    failed = False
    with quartus_lock():
        if busy := active_quartus():
            parser.exit(1, f'Quartus is active: {busy}. No module tests were launched.\n')
        memory = system_memory()
        if pressure(memory, starting=True):
            if memory['commit_fraction'] > WARN_COMMIT:
                print(f'Warning: Windows commit is {memory["commit_fraction"]:.1%} of its limit.', flush=True)
            parser.exit(1, 'Questa launch deferred by the memory preflight. '
                        f'Available RAM {memory["available_bytes"]/1e9:.2f} GB, '
                        f'system commit {memory["commit_fraction"]:.1%}.\n')

        for name in dict.fromkeys(args.cases or CASES):
            result = run_case(args.output.resolve(),name,CASES[name])
            print(f'{name}: {result["status"]} {result.get("checks", result.get("detail",""))}',flush=True)
            failed |= result['status'] not in ('passed','blocked by RTL')
            if result['status']=='resource-limited':
                break
    return int(failed)


if __name__=='__main__':
    raise SystemExit(main())
