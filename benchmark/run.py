from pathlib import Path
import argparse
from itertools import product
import os
import hashlib
import json
import re
import time

ROOT = Path(__file__).resolve().parent
RTL = ROOT.parent / 'rtl'
QUARTUS = Path(os.environ.get('QUARTUS_BIN', 'C:/intelFPGA_lite/22.1std/quartus/bin64')).resolve()
NAMES = {
    'array': 'array_mult_configurable',
    'comb_shift': 'shift_and_add_multiplier',
    'seq_shift': 'shift_and_add_multiplier_seq',
    'booth2': 'radix2_booth',
    'booth4': 'radix4_booth',
    'wallace': 'radix4_booth_wallace',
    'divider': 'seq_restoring_divider',
    'unrolled': 'unrolled_restoring_divider',
    'nonrestoring': 'seq_nonrestoring_divider',
    'matrix_seq': 'config_matrix_mult',
    'matrix_sys': 'systolic_matrix_mult',
    'matrix_custom': 'systolic_matrix_mult_custom',
}
SOURCES = {name: next(RTL.rglob(name + '.sv')) for name in NAMES.values()}
DIVIDERS = ('divider', 'unrolled', 'nonrestoring')
MULTIPLIERS = ('array', 'comb_shift', 'seq_shift', 'booth2', 'booth4', 'wallace')
MATRICES = ('matrix_seq', 'matrix_sys', 'matrix_custom')
WIDTHS = (8, 16, 32, 64, 128)
DIMS = (3, 5, 7)
COMBINATIONAL = ('array', 'comb_shift', 'wallace', 'unrolled')

def wallace_sources():
    return sorted((RTL / 'multipliers/booth_wallace').glob('*.sv'))

def design(name, size, signed=False):
    entity = NAMES[name]
    matrix = name.startswith('matrix')
    serial = name not in COMBINATIONAL
    if matrix:
        w, n = 8, size
        aw = 2*w+(n-1).bit_length()
        iw, ow = w*n*n, aw*n*n
    else:
        w = size
        iw, ow = w, 2*w
    ports = f'input logic clk, rst, start, input logic [{iw-1}:0] a,b, output logic [{ow-1}:0] result, output logic done'
    if name == 'unrolled':
        code = f'module bench({ports}); registered_unrolled_divider #(.W({w})) dut(.*); endmodule\n'
        return code, [SOURCES[entity], RTL / 'dividers/restoring_division_stage.sv',
                      ROOT / 'registered_unrolled_divider.sv']
    code = f"""module bench({ports});
    logic [{iw-1}:0] a_q, b_q;
    logic [{ow-1}:0] core_result;
    logic start_q, rst_q, core_done;
    always_ff @(posedge clk) begin
        a_q <= a;
        b_q <= b;
        start_q <= start;
        rst_q <= rst;
        result <= core_result;
        done <= core_done;
    end
"""
    extra = []
    if name == 'array':
        extra = [RTL / 'adders/FullAdder.sv']
        code += f'{entity} #({w}) dut(a_q, b_q, core_result);'
    if name == 'comb_shift':
        code += f'{entity} #({w}) dut(a_q, b_q, core_result);'
    if name == 'seq_shift':
        code += f'{entity} #({w}) dut(.clk(clk), .rst(rst_q), .start(start_q), .A(a_q), .B(b_q), .result(core_result), .done(core_done));'
    if name in ('booth2', 'booth4', 'wallace'):
        bw = w if signed else w + (1 if name == 'booth2' else 2)
        input_a = 'a_q' if signed else f"{{{bw-w}'b0,a_q}}"
        input_b = 'b_q' if signed else f"{{{bw-w}'b0,b_q}}"
        code += f'logic [{2*bw-1}:0] booth_result;\nassign core_result = booth_result[{ow-1}:0];\n'
        controls = '' if name == 'wallace' else ', .clk(clk), .reset(rst_q), .start(start_q), .done(core_done)'
        code += f"{entity} #({bw}) dut(.M({input_a}), .Q({input_b}), .result(booth_result){controls});"
        if name == 'wallace':
            extra = wallace_sources()
    if name in ('divider', 'nonrestoring'):
        code += f'{entity} #({w}) dut(.clk(clk), .rst(rst_q), .start(start_q), .dividend(a_q), .divisor(b_q), .quotient(core_result[{ow-1}:{w}]), .remainder(core_result[{w-1}:0]), .done(core_done));'
    if matrix:
        dims = f'[0:{n-1}][0:{n-1}]' if name == 'matrix_seq' else f'[0:{n*n-1}]'
        index = f'[i/{n}][i%{n}]' if name == 'matrix_seq' else '[i]'
        code += f"""
    logic signed [{w-1}:0] ma {dims}, mb {dims};
    wire signed [{aw-1}:0] mc {dims};
    genvar i;
    generate
    for (i=0; i<{n*n}; i=i+1) begin : flatten
        assign ma{index} = a_q[i*{w} +: {w}];
        assign mb{index} = b_q[i*{w} +: {w}];
        assign core_result[i*{aw} +: {aw}] = mc{index};
    end
    endgenerate
"""
        if name == 'matrix_seq':
            extra = [SOURCES['radix2_booth']]
            code += f'{entity} #(.N({n}), .W({w}), .ACC_W({aw})) dut(.clk(clk), .reset(rst_q), .start(start_q), .A(ma), .B(mb), .result(mc), .done(core_done));'
        else:
            pe = 'systolic_pe_custom.sv' if name == 'matrix_custom' else 'systolic_pe.sv'
            extra = [next(RTL.rglob(pe))]
            if name == 'matrix_custom':
                extra.extend(wallace_sources())
            code += f'{entity} #(.N({n}), .W({w}), .ACC_W({aw})) dut(.clk(clk), .rst(rst_q), .start(start_q), .matrix_A(ma), .matrix_B(mb), .matrix_C(mc), .done(core_done));'
    if not serial:
        code += '\nassign core_done = start_q;'
    return code+'\nendmodule\n', list(dict.fromkeys([SOURCES[entity], *extra]))

def project_files(name, size):
    code, sources = design(name, size)
    settings = [
        'FAMILY "Cyclone IV E"', 'DEVICE EP4CE22F17C6', 'TOP_LEVEL_ENTITY bench',
        'SEED 1', 'NUM_PARALLEL_PROCESSORS 2', 'MIN_CORE_JUNCTION_TEMP 0',
        'MAX_CORE_JUNCTION_TEMP 85', 'SDC_FILE bench.sdc',
        *(f'SYSTEMVERILOG_FILE {src.name}' for src in sources),
        'SYSTEMVERILOG_FILE bench.sv',
    ]
    qsf = ''.join(f'set_global_assignment -name {setting}\n' for setting in settings)
    qsf += ''.join(f'set_instance_assignment -name VIRTUAL_PIN ON -to {port}\n'
                   for port in ('a', 'b', 'result', 'rst', 'start', 'done'))
    files = {
        'bench.qpf': b'PROJECT_REVISION = "bench"\n',
        'bench.qsf': qsf.encode(),
        'bench.sdc': b'create_clock -name clk -period 10.000 [get_ports clk]\n',
        'bench.sv': code.encode(),
        'timing_summary.tcl': (ROOT / 'timing_summary.tcl').read_bytes(),
    }
    return files | {source.name: source.read_bytes() for source in sources}


def prepare_run(run, files):
    run.mkdir(parents=True)
    for filename, contents in files.items():
        (run / filename).write_bytes(contents)

STAGES = ('map', 'fit', 'sta')
STA_EXCLUSIONS = {('unrolled', 64)}


def fingerprint(files):
    digest = hashlib.sha256()
    for filename, contents in sorted(files.items()):
        digest.update(filename.encode())
        digest.update(hashlib.sha256(contents).digest())
    return digest.hexdigest()


def checkpoint(path, state):
    pending = path.with_suffix('.pending')
    with pending.open('w', encoding='utf-8') as record:
        json.dump(state, record, indent=2)
        record.write('\n')
        record.flush()
        os.fsync(record.fileno())
    pending.replace(path)


MEMORY_ERROR = re.compile(rb'out of (?:virtual )?memory|not enough (?:virtual )?memory|'
                          rb'commitment limit|failed to allocate memory|std::bad_alloc', re.I)


def logged_memory_error(path):
    with path.open('rb') as log:
        log.seek(max(0, path.stat().st_size - 65536))
        match = MEMORY_ERROR.search(log.read())
    return match[0].decode('ascii').lower() if match else ''


def compile_one(output, timeout, job, selected, wide_approved):
    # Keep these Windows-only imports out of verification and result extraction.
    from windows_guard import active_quartus, run_guarded

    name, size = job
    run = output / f'{name}_{size}'
    state_path = run / 'checkpoint.json'
    files = project_files(name, size)
    identity = fingerprint(files)
    if run.exists():
        if not state_path.exists():
            raise RuntimeError(f'{run} has legacy or interrupted output. Preserve it and use a fresh root.')
        state = json.loads(state_path.read_text())
        if state['input_sha256'] != identity or state['tool_dir'] != str(QUARTUS):
            raise RuntimeError(f'{run} used different inputs or tools. Use a fresh root.')
        if any(not (run / filename).is_file() or (run / filename).read_bytes() != contents
               for filename, contents in files.items()):
            raise RuntimeError(f'{run} project files have changed. No stage was started.')
    else:
        prepare_run(run, files)
        state = {'case': run.name, 'input_sha256': identity, 'tool_dir': str(QUARTUS), 'stages': {}}
        checkpoint(state_path, state)

    results = state['stages']
    for stage in STAGES:
        if stage not in selected:
            continue
        if stage in results:
            print(f'{run.name}: preserved {stage} {results[stage]["status"]}', flush=True)
            if results[stage]['status'] != 'passed':
                return False
            continue
        if any(results.get(prior, {}).get('status') != 'passed' for prior in STAGES[:STAGES.index(stage)]):
            print(f'{run.name}: {stage} requires completed earlier stages', flush=True)
            return False
        if stage == 'sta' and job in STA_EXCLUSIONS:
            print(f'{run.name}: previously resource-limited STA is excluded by request', flush=True)
            return False
        if stage == 'sta' and size >= 64 and name in COMBINATIONAL and not wide_approved:
            print(f'{run.name}: STA requires explicit case approval', flush=True)
            return False
        if busy := active_quartus():
            raise RuntimeError(f'An existing Quartus process is active: {busy}. No new stage was started.')

        exe = str(QUARTUS / f'quartus_{stage}.exe')
        command = [exe, '-t', 'timing_summary.tcl'] if stage == 'sta' else [exe, 'bench', '-c', 'bench']
        results[stage] = {'status': 'running', 'command': command}
        checkpoint(state_path, state)
        started = time.monotonic()
        try:
            with (run / f'{stage}.log').open('xb') as log, (run / f'{stage}.memory.jsonl').open('x') as events:
                status, detail = run_guarded(command, run, log, events, timeout)
        except (OSError, RuntimeError) as error:
            status, detail = 'guard-error', str(error)
        if status == 'failed' and (failure := logged_memory_error(run / f'{stage}.log')):
            status, detail = 'resource-limited', f'Quartus reported {failure}'
        elapsed = time.monotonic() - started
        sample_log = run / f'{stage}.memory.jsonl'
        peaks = {'tree_private_bytes': None, 'peak_job_commit_bytes': None}
        if sample_log.is_file():
            with sample_log.open() as samples:
                for line in samples:
                    sample = json.loads(line)
                    for field in peaks:
                        if field in sample:
                            peaks[field] = max(peaks[field] or 0, sample[field])
        results[stage].update(
            status=status, detail=detail, elapsed_seconds=round(elapsed, 3),
            peak_sampled_private_bytes=peaks['tree_private_bytes'],
            peak_job_commit_bytes=peaks['peak_job_commit_bytes'],
        )
        checkpoint(state_path, state)
        print(f'{run.name} {stage}: {status} {detail}'.rstrip(), flush=True)
        if status in ('resource-limited', 'guard-error'):
            raise RuntimeError(f'{run.name}: stopped the batch after {stage} {status}.')
        if status != 'passed':
            return False
    return True


def jobs(include_slow=False):
    for w in (16, 128, 32, 64, 8):
        for name in (*MULTIPLIERS, *DIVIDERS):
            if include_slow or w != 128 or name not in ('array', 'comb_shift'):
                yield name, w
    yield from product(MATRICES, DIMS)

def parse_jobs(items, defaults):
    selected = [(name, int(size)) for name, size in (key.rsplit('_', 1) for key in items)] if items else list(defaults)
    for name, size in selected:
        if name not in NAMES or size not in (DIMS if name in MATRICES else WIDTHS):
            raise ValueError(f'Unsupported case {name}_{size}')
    return list(dict.fromkeys(selected))

def main():
    from windows_guard import quartus_lock

    parser = argparse.ArgumentParser(description='Run one memory-guarded Quartus stage at a time.')
    parser.add_argument('--output', type=Path, required=True, help='Absolute run directory without ampersands.')
    parser.add_argument('--timeout', type=int, default=480, help='Limit per stage, in seconds.')
    parser.add_argument('--stage', action='append', choices=STAGES, help='Select one or more stages.')
    parser.add_argument('--approve-wide-sta', action='append', default=[], metavar='CASE',
                        help='Explicit user authorization for one 64/128-bit combinational case.')
    parser.add_argument('cases', nargs='*', help='Optional case IDs, such as unrolled_16 or matrix_custom_7.')
    args = parser.parse_args()
    output = args.output.resolve()
    if any(char in str(output) for char in "^&?*|<>;'"):
        parser.error('Quartus does not support this output path.')
    if args.timeout <= 0:
        parser.error('The stage timeout must be positive.')
    if not all((QUARTUS / f'quartus_{stage}.exe').is_file() for stage in STAGES):
        parser.error('Set QUARTUS_BIN to the Quartus executable directory.')
    cases = parse_jobs(args.cases, jobs())
    wide = {f'{name}_{size}' for name,size in cases if name in COMBINATIONAL and size >= 64}
    if set(args.approve_wide_sta) - wide:
        parser.error('Wide STA approval must name a selected 64/128-bit combinational case.')
    try:
        with quartus_lock():
            successful = True
            for case in cases:
                label = f'{case[0]}_{case[1]}'
                completed = compile_one(output, args.timeout, case, args.stage or STAGES,
                                        label in args.approve_wide_sta)
                successful = successful and completed
            return 0 if successful else 1
    except (OSError, RuntimeError) as error:
        parser.exit(1, f'{error}\n')


if __name__ == '__main__':
    raise SystemExit(main())
