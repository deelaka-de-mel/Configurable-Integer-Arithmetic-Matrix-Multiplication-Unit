"""Run reproducible, self-checking RTL cases in separate Questa libraries."""
import argparse
import os
from pathlib import Path
import re

from run import COMBINATIONAL, DIVIDERS, MATRICES, WIDTHS, ROOT, design, jobs, parse_jobs

QUESTA = Path(os.environ.get('QUESTA_BIN', 'C:/intelFPGA_lite/22.1std/questa_fse/win64')).resolve()
SIGNED_CORES = ('booth2', 'booth4', 'wallace')
STATES = {'seq_shift': 2, 'booth2': 2, 'booth4': 2, 'divider': 2, 'nonrestoring': 1}
SUMMARY = re.compile(r'RESULT tests=(\d+) compute=(\d+) latency=(\d+) ii=(\d+)')


def run_questa(out, sources, top, defines=(), params=(), timeout=300):
    """Compile and run one explicit-source simulation in a fresh case directory."""
    from windows_guard import run_guarded

    commands = [
        ('vlib', ['work']),
        ('vlog', ['-sv', *defines, *map(str, sources)]),
        ('vsim', ['-c', '-onfinish', 'stop', '-voptargs=-suppress 14408', '-suppress', '16154',
                  *params, f'work.{top}', '-do', 'run -all; quit -f']),
    ]
    for stage, args in commands:
        command = [str(QUESTA / f'{stage}.exe'), *args]
        with (out / f'{stage}.log').open('xb') as log, (out / f'{stage}.memory.jsonl').open('x') as events:
            status, detail = run_guarded(command, out, log, events, timeout)
        if status != 'passed':
            return stage, status, detail
    return 'vsim', 'passed', ''


def simulate(output, name, size, signed):
    suffix = '_signed' if signed else ''
    out = output / f'{name}_{size}{suffix}'
    out.mkdir(parents=True)
    code, sources = design(name, size, signed=signed)
    (out / 'bench.sv').write_text(code)
    defines = []
    if name in MATRICES:
        top = 'matrix_arithmetic_tb'
        params = [f'-gN={size}']
        if name != 'matrix_seq':
            defines = ['+define+SYSTOLIC_MATRIX', '+define+SYSTOLIC_' +
                       ('CUSTOM' if name == 'matrix_custom' else 'BASELINE')]
    else:
        top = 'scalar_arithmetic_tb'
        params = [
            f'-gW={size}', f'-gDIVIDE={int(name in DIVIDERS)}',
            f'-gSIGNED_MODE={int(signed)}', f'-gCOMBINATIONAL={int(name in COMBINATIONAL)}',
            f'-gEXHAUSTIVE={int(size == 8 and name in DIVIDERS)}',
        ]
        if name in STATES:
            defines = [f'+define+SCALAR_COMPUTE_STATE={STATES[name]}']
    testbench = ROOT.parent / 'testbench' / f'{top}.sv'
    stage, status, detail = run_questa(out, [*sources, out/'bench.sv', testbench], top, defines, params)
    if status != 'passed':
        return f'{stage} {status}: {detail}'
    transcript = (out / 'vsim.log').read_text(errors='replace')
    result = SUMMARY.search(transcript)
    if not result or re.search(r'\*\* (Fatal|Error):', transcript):
        return 'Assertion failed'
    (out / 'result.txt').write_text(result[0]+'\n')
    return result[0]


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('cases', nargs='*', help='Case IDs. Append _signed for a native signed Booth run.')
    args = parser.parse_args()
    output = args.output.resolve()
    if not (QUESTA/'vsim.exe').is_file():
        parser.error('Set QUESTA_BIN to the directory containing vsim.exe.')
    if args.cases:
        selected = [(key.removesuffix('_signed'), key.endswith('_signed')) for key in args.cases]
    else:
        selected = [(f'{name}_{size}', False) for name, size in jobs(include_slow=True)]
        selected += [(f'{name}_{w}', True) for name in SIGNED_CORES for w in WIDTHS]
    from windows_guard import active_quartus, quartus_lock

    failures = 0
    with quartus_lock():
        if busy := active_quartus():
            parser.exit(1, f'Quartus is active: {busy}. No simulation was started.\n')
        for key, signed in selected:
            (name, size), = parse_jobs([key], ())
            if signed and name not in SIGNED_CORES:
                parser.error(f'{key} has no native signed mode.')
            label = key + ('_signed' if signed else '')
            case_dir = output / label
            if case_dir.exists():
                result = case_dir / 'result.txt'
                status = result.read_text().strip() if result.is_file() else 'Interrupted'
                failures += not status.startswith('RESULT')
                print(f'{label}: preserved {status}', flush=True)
                continue
            status = simulate(output, name, size, signed)
            if not status.startswith('RESULT'):
                failures += 1
                (output / label / 'result.txt').write_text(status+'\n')
            print(f'{label}: {status}', flush=True)
            if 'resource-limited' in status:
                break
    raise SystemExit(bool(failures))
