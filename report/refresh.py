"""Refresh the existing LaTeX report using the restricted benchmark snapshot."""
import csv
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEX = ROOT / 'report/main.tex'
SNAPSHOT = ROOT / 'benchmark/restricted-results.csv'
STAGES = ROOT / 'benchmark/restricted-stages.csv'
LABEL = {
    'array':'Configurable array', 'comb_shift':'Combinational shift-and-add',
    'seq_shift':'Sequential shift-and-add', 'booth2':'Radix-2 Booth',
    'booth4':'Radix-4 Booth', 'wallace':'Booth--Wallace',
    'divider':'Sequential restoring', 'unrolled':'Unrolled restoring',
    'nonrestoring':'Sequential non-restoring', 'matrix_seq':'Sequential',
    'matrix_sys':'Systolic (inferred DSPs)', 'matrix_custom':'Systolic (custom Booth--Wallace)',
}
MULTIPLIERS = tuple(LABEL)[:6]
DIVIDERS = ('divider','unrolled','nonrestoring')
MATRICES = ('matrix_seq','matrix_sys','matrix_custom')
WIDTHS = (8,16,32,64,128)
DIMS = (3,5,7)
MISSING = r'\textemdash{}'


def rows(path):
    with path.open(newline='',encoding='utf-8-sig') as source:
        return list(csv.DictReader(source))


def numeric(value, digits=0):
    return f'{float(value):,.{digits}f}' if value else MISSING


def table(caption, spec, headings, content):
    return '\n'.join((
        r'\begin{longtable}{@{}'+spec+r'@{}}',
        r'\caption{'+caption+r'}\\',
        r'\toprule', ' & '.join(map(str,headings))+r'\\\midrule', r'\endfirsthead',
        r'\toprule', ' & '.join(map(str,headings))+r'\\\midrule', r'\endhead',
        *(' & '.join(map(str,line))+r'\\' for line in content),
        r'\bottomrule', r'\end{longtable}',
    ))


def timing_state(row):
    if row['timing_status']=='resource-limited':
        return 'Resource-limited'
    if row['fit'] in ('NF','map failed'):
        return {'NF':'No fit','map failed':'Synthesis failed'}[row['fit']]
    if row['timing_status']=='measured':
        return 'Measured'
    return 'Unavailable'


def select(data, names, size, field):
    candidates = [name for name in names if data[name,size]['verification']=='Pass'
                  and data[name,size]['fit']=='Fit' and data[name,size][field]]
    return min(candidates,key=lambda name:float(data[name,size][field]),default=None)


def chosen(data,names,size,field):
    name = select(data,names,size,field)
    if not name:
        return 'Pending verification or measurement'
    return LABEL[name]


def architecture_section(title,names,data):
    text = [r'\chapter{'+title+'}']
    for widths,group in ((WIDTHS[:3],'Small widths'),(WIDTHS[3:],'Large widths')):
        text.append(r'\section{'+group+'}')
        measured=[]
        for w in widths:
            for name in names:
                d=data[name,w]
                measured.append((w,LABEL[name],numeric(d['les']),numeric(d['ffs']),
                                 numeric(d['mhz'],2),numeric(d['cycles']),numeric(d['latency'],2),
                                 timing_state(d)))
        text.append(r'\small')
        text.append(table(f'{group} comparison.','rlrrrrrl',
            ('Bits','Architecture','LEs','FFs','MHz','Cycles','ns','Timing'),measured))
        text.append(r'\normalsize')
    if names == DIVIDERS:
        text.append(r'\clearpage')
    text.append(r'\section{Selection across widths}')
    text.append(table('Selections among fitted designs with passing RTL checks.',
                      r'lp{0.38\textwidth}p{0.38\textwidth}',
                      ('Width','Minimum logic elements','Minimum estimated latency'),
                      [(w,chosen(data,names,w,'les'),chosen(data,names,w,'latency')) for w in WIDTHS]))
    for w in (16,128):
        small = select(data,names,w,'les')
        fast = select(data,names,w,'latency')
        if small and fast and small != fast:
            area, speed = data[small,w],data[fast,w]
            text.append(
                f'At {w} bits, {LABEL[small]} uses {numeric(area["les"])} LEs. '
                f'{LABEL[fast]} takes {numeric(speed["latency"],2)} ns estimated and '
                f'uses {numeric(speed["les"])} LEs.'
            )
    return text


def main():
    source = TEX.read_text(encoding='utf-8')
    prefix = source.split(r'\chapter{Part A:',1)[0].split(r'\section{Restricted timing experiments}',1)[0].rstrip()
    bibliography = source[source.index(r'\begin{thebibliography}'):]
    prefix = prefix.replace('Divider results establish the behavior of a single available architecture.',
                            'The divider comparison includes sequential restoring, unrolled restoring and sequential non-restoring architectures.')
    prefix = prefix.replace('Separate logic-only and inferred-DSP systolic builds',
                            'Custom Booth--Wallace logic and an inferred-DSP baseline')
    all_rows=rows(SNAPSHOT)
    data={(d['architecture'],int(d['size'])):d for d in all_rows if d['mode']=='benchmark'}
    stages=rows(STAGES)
    sections=[prefix,r'''
\section{Restricted timing experiments}
New Quartus stages ran one at a time with two Quartus processors and a 6 GiB Windows Job Object commit cap. The guarded TimeQuest script reports one setup corner and a clock frequency summary. Reported setup slack uses the experiment's 10 ns SDC and does not include board I/O delays. The estimate at restricted Fmax serves the architecture comparison. Negative setup slack indicates that a design missed the 100 MHz target.
 
The tables distinguish measured timing, resource-limited timing, tool failure and unavailable measurements. Cycle counts come from RTL simulation. An estimated execution time is shown only where timing and passing RTL measurements are both present. A blank timing result has no implied frequency or latency. Prior results are included when the wrapper and RTL sources match.
''']
    sections += architecture_section('Part A: Integer Multiplier Architecture Selection',MULTIPLIERS,data)
    sections.append(r'''
The signed radix-4 core was corrected to widen the partial product that can arise when the multiplicand is the minimum signed value. Signed Booth verification is separate from the unsigned Quartus comparison. At 128 bits the Booth--Wallace fit exceeded logic capacity in the earlier experiment. The array and combinational shift-and-add have no completed 128-bit fit. The large-width latency selection is limited to configurations with measurements.
''')
    sections += architecture_section('Part B: Integer Divider Architecture Selection',DIVIDERS,data)
    sections.append(r'''
For division by zero, all three architectures return an all-ones quotient and the input dividend as the remainder. The unrolled core uses a combinational stage per dividend bit. Its registered wrapper can accept an operation every clock cycle, subject to timing closure. This structural throughput expectation gives no clock frequency for an unmeasured width.

The 64-bit unrolled divider fitted at 8,261 LEs (37.01\% of the device). Its original TimeQuest run exhausted system commit, so its timing remains resource-limited. The 128-bit unrolled design encountered a synthesis stack overflow before fitting. These are distinct limitations.
''')
    sections += [r'\chapter{Part C: Matrix Multiplication Architecture Selection}',r'\small',
        table('Matrix results with signed 8-bit inputs.',r'rlrrrrr',
              ('Size','Architecture','LEs','DSPs','MHz','Cycles','ns'),
              [(n,LABEL[name],numeric(data[name,n]['les']),numeric(data[name,n]['dsp']),
                numeric(data[name,n]['mhz'],2),numeric(data[name,n]['cycles']),
                numeric(data[name,n]['latency'],2)) for n in DIMS for name in MATRICES]),
        r'\normalsize',
        r'''The sequential design shares a Booth multiplier. The custom systolic design uses the repository's combinational Booth--Wallace multiplier in each processing element. Each matrix comparison preserves full signed dot-product precision. The inferred-DSP implementation is a reference baseline for the cost of a device-supported multiply. The expected compute window is \(3N-2\) cycles for either systolic grid, excluding control and register overhead. The verification table records the actual observed compute cycles.''']
    sections += [r'\chapter{Functional Verification}',r'''
Scalar reference checks cover the unsigned comparison interfaces and native signed Booth modes. The SystemVerilog benches cover boundary and seeded random operands, division identities and sequential reset recovery. Matrix checks compare entire results and check the systolic MAC count for every processing element. Counts below include completed checks from the current suite. A missing count is an unverified case.
''',r'\small',
        table('Scalar RTL checks per width.','lrrrrr',
              ('Architecture and mode',*WIDTHS),
              [(LABEL[name]+(' (signed)' if mode=='signed' else ''),
                *(numeric(next((d['tests'] for d in all_rows if d['architecture']==name
                               and d['mode']==mode and int(d['size'])==w
                               and d['verification']=='Pass'),'')) for w in WIDTHS))
               for name,mode in dict.fromkeys((d['architecture'],d['mode']) for d in all_rows
                                              if d['architecture'] not in MATRICES)]),
        table('Matrix RTL reference checks and observed timing.','rlrrr',
              ('Size','Architecture','Passed','Compute cycles','Start to done'),
              [(n,LABEL[name],numeric(data[name,n]['tests']),numeric(data[name,n]['compute']),
                numeric(data[name,n]['cycles'])) for n in DIMS for name in MATRICES]),
        r'\normalsize']
    sections += [r'\chapter{Final Selections and Conclusions}',
        table('Selected architectures by objective and width.',
              r'rlp{0.28\textwidth}p{0.28\textwidth}',
              ('Width','Operation','Minimum area','Minimum latency'),
              [(w,op,chosen(data,names,w,'les'),chosen(data,names,w,'latency')) for w in WIDTHS
               for op,names in (('Multiplication',MULTIPLIERS),('Division',DIVIDERS))]),
        table('Matrix performance selection among custom-arithmetic designs.',
              r'lp{0.62\textwidth}',('Dimension','Selected architecture'),
              [(n,chosen(data,('matrix_seq','matrix_custom'),n,'latency')) for n in DIMS]),
        r'''The selections apply to the measured device, timing corner and registered interface. Missing wide combinational measurements leave the corresponding performance rankings provisional. Logic usage and setup closure should be considered alongside the latency estimate when choosing a design for a fixed system clock.''']
    sections += [r'\appendix\chapter{Experiment Evidence}',r'''
The guarded stage CSV contains elapsed wall time, sampled peak private memory for the process tree, the Windows Job Object peak commit, measured resources and measured timing. Private memory is sampled once per second and can miss a shorter peak. The kernel peak is shown separately. Historical Quartus virtual-memory figures are outside these measurements.

The original TimeQuest command used the installed default script. Source inspection found combined setup, hold, recovery and removal analysis, multiple operating corners, timing-closure recommendations and optional worst-path reports. A completed comparison log has three corner sections and 100 setup plus 100 hold detailed rows per corner. The failed run did not identify the internal query that triggered memory growth. The new Tcl script omits detailed paths and analyzes a single corner.
''',
        table('Guarded Quartus runs. Elapsed seconds are summed across recorded stages.',
              'lrrrrl',('Case','Seconds','Peak private MiB','Peak job MiB','LEs','Last stage'),
              grouped_stages(stages)),
        r'''The audit and raw timing evidence accompany the benchmark data. Historical 64-bit unrolled divider timing remains excluded from execution. Further wide combinational timing requires approval.''',
        r'\raggedright',bibliography]
    TEX.write_text('\n\n'.join(sections),encoding='utf-8')


def grouped_stages(stages):
    grouped={}
    for record in stages:
        grouped.setdefault(record['case'],[]).append(record)
    for case, group in grouped.items():
        last=group[-1]
        private=max(float(s['peak_sampled_private_bytes'] or 0) for s in group)
        commit=max(float(s['peak_job_commit_bytes'] or 0) for s in group)
        elapsed=sum(float(s['elapsed_seconds'] or 0) for s in group)
        yield (r'\ip{'+case+'}',numeric(str(elapsed),2),numeric(str(private/2**20),1) if private else MISSING,
               numeric(str(commit/2**20),1) if commit else MISSING,
               numeric(last['les']),last['stage']+' '+last['status'])


if __name__=='__main__':
    main()
