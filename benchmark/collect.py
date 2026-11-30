"""Consolidate independently verified RTL and post-fit Quartus observations."""
import argparse
import csv
import json
from pathlib import Path
import re
import zipfile

from run import COMBINATIONAL, MATRICES, jobs, design
from simulate import SUMMARY, SIGNED_CORES
from run import WIDTHS

RESOURCE_FIELDS = {
    'les': 'Total logic elements', 'lut_functions': 'Total combinational functions',
    'ffs': 'Total registers', 'dsp': 'Embedded Multiplier 9-bit elements',
    'ram': 'Total memory bits', 'pins': 'Total pins', 'virtual_pins': 'Total virtual pins',
}
METRICS = ('util_pct','mhz','slack','period_ns','compute','cycles','ii','latency',
           'throughput_ops_s','adp_le_ns','tests')
FILES = ('bench.qpf','bench.qsf','bench.sdc','bench.map.rpt','bench.fit.rpt','bench.sta.rpt',
         'bench.map.summary','bench.fit.summary','bench.sta.summary','map.log','fit.log',
         'sta.log','status.txt','vlog.log','vsim.log','result.txt',
         'checkpoint.json','map.memory.jsonl','fit.memory.jsonl','sta.memory.jsonl',
         'timing_summary.tcl','bench.safe-fmax.rpt','bench.safe-setup.rpt',
         'vlib.memory.jsonl','vlog.memory.jsonl','vsim.memory.jsonl')


def read(path):
    return path.read_text(errors='replace') if path.is_file() else ''


def matching(directory, name, size):
    wrapper, files = design(name, size)
    if read(directory/'bench.sv').strip() != wrapper.strip():
        return False
    return all(read(directory/file.name).strip() == read(file).strip() for file in files)


def fit_data(directory):
    fit = read(directory/'bench.fit.summary')
    sta = read(directory/'bench.sta.rpt')
    stage = read(directory/'status.txt').replace(r'\n','').strip()
    manifest = read(directory/'checkpoint.json')
    guarded = json.loads(manifest)['stages'] if manifest else {}
    timing = guarded.get('sta', {})
    details = ''
    # The memory incident was traced independently of this collector.
    if directory.name == 'unrolled_64' and not manifest and not sta and (directory/'sta.log').exists():
        timing = {'status': 'resource-limited', 'detail': 'Windows commit exhaustion in prior TimeQuest run'}
    if 'Fitter Status : Successful' in fit and (not manifest or guarded.get('fit', {}).get('status') == 'passed'):
        fields = {}
        for key, label in RESOURCE_FIELDS.items():
            metric = re.search(rf'^\s*{label}\s*:\s*([\d,]+)',fit,re.M)
            if metric:
                fields[key] = int(metric[1].replace(',',''))
        fields['util_pct'] = 100*fields['les']/22320
        if timing and timing['status'] != 'passed':
            fields['timing_status'] = timing['status']
            return 'Fit', fields, f'STA {timing["status"]}: {timing.get("detail","")}'
        if manifest:
            fmax = read(directory/'bench.safe-fmax.rpt')
            setup = read(directory/'bench.safe-setup.rpt')
            fmax_header, setup_header = '', ''
        else:
            fmax = setup = sta
            fmax_header = r'^; Slow 1200mV 85C Model Fmax Summary.*?\n'
            setup_header = r'^; Slow 1200mV 85C Model Setup Summary.*?\n'
        match = re.search(fmax_header+r';[ \t]*([\d.]+) MHz\s*;\s*([\d.]+) MHz\s*;\s*clk\s*;',fmax,re.S|re.M)
        if match:
            fields['mhz'] = float(match[2])
            fields['period_ns'] = 1000 / fields['mhz']
        slack = re.search(setup_header+r';\s*clk\s*;\s*(-?[\d.]+)\s*;',setup,re.S|re.M)
        if slack:
            fields['slack'] = float(slack[1])
        fields['timing_status'] = 'measured' if match and slack else 'unavailable'
        if not match or not slack:
            details = 'No completed constrained timing summary'
        return 'Fit', fields, details

    for step in ('map', 'fit'):
        record = guarded.get(step,{})
        if record.get('status') in ('resource-limited','guard-error','timeout','running'):
            return record['status'], {}, f'{step}: {record.get("detail","interrupted")}'
        if record.get('status') == 'failed':
            stage = f'{step} failed'
    if 'Fitter Status : Failed' in fit or stage == 'fit failed':
        status, log = 'NF', read(directory/'fit.log')
    elif stage in ('map failed','map timeout','fit timeout'):
        status, log = stage, read(directory/f'{stage.split()[0]}.log')
    else:
        return 'Incomplete', {}, 'No completed Quartus result'
    diagnostic = re.search(r'^(?:\*\*\* Fatal Error:|Internal Error:|Error \(\d+\):)[^\n]+',log,re.M)
    return status, {}, diagnostic[0] if diagnostic else stage


def verification(outputs, name, size, mode):
    suffix = '_signed' if mode == 'signed' else ''
    key = f'{name}_{size}{suffix}'
    paths = [output / key for output in outputs]
    path = next((p for p in paths if SUMMARY.fullmatch(read(p/'result.txt').strip())),
                next((p for p in paths if p.exists()),paths[0]))
    verified = read(path/'result.txt').strip()
    match = SUMMARY.fullmatch(verified)
    if not match:
        return path, verified or 'Not verified', {}
    keys = ('tests','compute','cycles','ii')
    metrics = dict(zip(keys,map(int,match.groups())))
    if name in COMBINATIONAL:
        metrics['compute'] = None  # purely combinational core
    return path, 'Pass', metrics


def collect(fit_roots, reuse, sim, output, evidence, stage_csv=None):
    rows = []
    cases = [(name,size,'benchmark') for name,size in jobs(include_slow=True)]
    cases += [(name,size,'signed') for name in SIGNED_CORES for size in WIDTHS]
    with zipfile.ZipFile(evidence,'w',compression=zipfile.ZIP_DEFLATED) as archive:
        for name,size,mode in cases:
            key = f'{name}_{size}'
            row = dict(architecture=name, size=size, mode=mode, fit='NT', fit_source='', timing_status='',
                       verification='', detail='')
            row.update(dict.fromkeys((*RESOURCE_FIELDS,*METRICS)))
            sim_case, verified, measured = verification(sim,name,size,mode)
            row.update(measured)
            row['verification'] = verified
            if sim_case.exists():
                for path in sim_case.iterdir():
                    if path.is_file() and (path.name in FILES or path.suffix=='.sv'):
                        archive.write(path, f'verification/{sim_case.name}/{path.name}')
            if mode == 'benchmark':
                candidates = [root/key for root in fit_roots if (root/key).is_dir()]
                # The latest guarded attempt can coexist with an earlier successful fit.
                current = next((p for p in candidates if fit_data(p)[1].get('timing_status')=='measured'),
                               next((p for p in candidates if fit_data(p)[0]=='Fit'),
                                    candidates[0] if candidates else None))
                old = reuse/key if reuse else None
                if current:
                    if not matching(current,name,size):
                        raise ValueError(f'Fit sources differ from current design: {current}')
                    row['fit_source'] = 'Guarded follow-up' if (current/'checkpoint.json').is_file() else 'Earlier project run'
                elif old and old.is_dir() and matching(old,name,size):
                    current = old
                    row['fit_source'] = 'Matched prior run'
                if current:
                    row['fit'], hardware, row['detail'] = fit_data(current)
                    row.update(hardware)
                    for path in current.iterdir():
                        if path.is_file() and (path.name in FILES or path.suffix=='.sv'):
                            archive.write(path, f'quartus/{key}/{path.name}')
                elif size == 128 and name in ('array','comb_shift'):
                    row['detail'] = 'Staged out after older 128-bit runs ended in synthesis'
                if row['mhz'] and row['cycles'] and verified=='Pass':
                    row['latency'] = row['period_ns']*row['cycles']
                    row['throughput_ops_s'] = 1e6*row['mhz']/row['ii']
                    row['adp_le_ns'] = row['les']*row['latency']
            rows.append(row)
        with output.open('w',newline='',encoding='utf-8') as stream:
            writer = csv.DictWriter(stream,fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
        archive.write(output, output.name)
        if stage_csv:
            collect_stages(fit_roots, stage_csv, archive)

    print(f'{len(rows)} rows, {sum(row["fit"]=="Fit" for row in rows)} fits, '
          f'{sum(row["verification"]=="Pass" for row in rows)} passing RTL cases')


def collect_stages(fit_roots, destination, archive):
    keys = ('case','stage','status','elapsed_seconds','peak_sampled_private_bytes',
            'peak_job_commit_bytes','les','util_pct','mhz','setup_slack_ns','detail','directory')
    with destination.open('w',newline='',encoding='utf-8') as out:
        writer = csv.DictWriter(out,fieldnames=keys)
        writer.writeheader()
        for root in fit_roots:
            for manifest in sorted(root.glob('*/checkpoint.json')):
                directory = manifest.parent
                checkpoint = json.loads(read(manifest))
                _, fit, _ = fit_data(directory)
                for stage, record in checkpoint['stages'].items():
                    row = {key:record.get(key) for key in keys}
                    row.update(case=checkpoint['case'],stage=stage,directory=str(directory))
                    if stage in ('fit','sta'):
                        row.update(les=fit.get('les'),util_pct=fit.get('util_pct'))
                    if stage == 'sta':
                        row.update(mhz=fit.get('mhz'),setup_slack_ns=fit.get('slack'))
                    writer.writerow(row)
                for path in directory.iterdir():
                    if path.is_file() and (path.name in FILES or path.suffix == '.sv'):
                        archive.write(path,f'guarded/{root.name}/{directory.name}/{path.name}')
    archive.write(destination,destination.name)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fit', type=Path, action='append', required=True,
                        help='Fit roots in priority order. Use a new root for corrected or retried runs.')
    parser.add_argument('--reuse', type=Path, help='Optional previous root with source matching.')
    parser.add_argument('--sim', type=Path, action='append', required=True)
    parser.add_argument('--csv', type=Path, default=Path('benchmark/results.csv'))
    parser.add_argument('--evidence', type=Path, default=Path('benchmark/evidence.zip'))
    parser.add_argument('--stage-csv', type=Path, help='Separate guarded-stage telemetry table.')
    args = parser.parse_args()
    collect(args.fit,args.reuse,args.sim,args.csv,args.evidence,args.stage_csv)
