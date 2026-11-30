"""Exercise live Windows containment with small, disposable Python workloads."""
import argparse
import json
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

import windows_guard as guard
from run import compile_one

MIB = 1024**2


def run_case(root, name, source, limit, timeout=10):
    with (root/f'{name}.log').open('xb') as output, (root/f'{name}.memory.jsonl').open('x') as events:
        return guard.run_guarded([sys.executable, '-c', source], root, output, events, timeout, budget=limit)


def policy_boundaries():
    assert guard.pressure({'available_bytes': guard.START_FREE-1, 'commit_fraction': .30},starting=True) == 'physical-memory'
    assert guard.pressure({'available_bytes': guard.START_FREE, 'commit_fraction': .30},starting=True) is None
    assert guard.pressure({'available_bytes': guard.STOP_FREE-1, 'commit_fraction': .30}) == 'physical-memory'
    assert guard.pressure({'available_bytes': guard.STOP_FREE, 'commit_fraction': .75}) is None
    assert guard.pressure({'available_bytes': guard.STOP_FREE, 'commit_fraction': .75001}) == 'system-commit'


def events(root, case):
    return [json.loads(line) for line in (root/f'{case}.memory.jsonl').read_text().splitlines()]


def verify(root):
    policy_boundaries()
    blocked = dict(guard.system_memory(), available_bytes=guard.START_FREE-1)
    with guard.quartus_lock():
        with patch.object(guard,'system_memory',return_value=blocked):
            refused = run_case(root,'refused','raise AssertionError("unexpected launch")',48*MIB)
        assert refused == ('resource-limited','physical-memory')
        assert not any(entry['event']=='started' for entry in events(root,'refused'))

        # This check allocates well below 64 MiB. Allow the diagnostic at 3-4 GB
        # of real free RAM while keeping the production launch floor at 4 GB.
        child = 'import time; data=bytearray(8*1024**2); time.sleep(2.5)'
        tree = f'import subprocess,sys; subprocess.run([sys.executable,"-c",{child!r}],check=True)'
        denied = (
            'import time\n'
            'try:\n'
            '    data=bytearray(128*1024**2)\n'
            'except MemoryError:\n'
            '    print("allocation refused by Windows", flush=True)\n'
            '    time.sleep(3)\n'
            '    raise SystemExit(99)\n'
            'raise SystemExit(98)\n'
        )
        # Under the 48 MiB Job Object hard limit, the 128 MiB request cannot commit.
        oom_tree = f'import subprocess,sys; sys.exit(subprocess.call([sys.executable,"-c",{denied!r}]))'
        with patch.object(guard,'START_FREE',guard.STOP_FREE):
            assert run_case(root,'tree',tree,48*MIB) == ('passed','')
            samples = [entry for entry in events(root,'tree') if entry['event']=='sample']
            live = [entry for entry in samples if len(entry['processes']) >= 2]
            assert len(live)>=2 and all(entry['tree_private_bytes']>8*MIB for entry in live)
            assert run_case(root,'hard-limit',oom_tree,48*MIB) == ('resource-limited','job-memory-limit')

            actual = guard.system_memory()
            readings = iter((actual, actual, dict(actual, commit_fraction=.66), dict(actual, commit_fraction=.76)))
            with patch.object(guard,'system_memory',side_effect=lambda: next(readings)):
                assert run_case(root,'commit-stop','import time; time.sleep(5)',48*MIB) == (
                    'resource-limited','system-commit')
            marks = events(root,'commit-stop')
            assert any(entry['event']=='system-commit-warning' for entry in marks)
            assert marks[-1]['event']=='terminated'
            physical = iter((actual, actual, dict(actual, available_bytes=guard.STOP_FREE-1)))
            with patch.object(guard,'system_memory',side_effect=lambda: next(physical)):
                assert run_case(root,'physical-stop','import time; time.sleep(5)',48*MIB) == (
                    'resource-limited','physical-memory')
            assert run_case(root,'timeout',tree,48*MIB,timeout=1.25) == ('timeout','stage time limit')
    for name in ('hard-limit','commit-stop','physical-stop','timeout'):
        assert events(root,name)[-1]['remaining_processes'] == 0

    with patch.object(guard, 'active_quartus', return_value=[]), patch.object(
        guard, 'run_guarded', side_effect=[('passed',''), ('passed',''), ('failed','test failure')]
    ) as fake:
        case = ('wallace',64)
        output = root/'resumable'
        assert compile_one(output,10,case,('map','fit'),False)
        assert not compile_one(output,10,case,('sta',),False)
        assert fake.call_count == 2
        assert not compile_one(output,10,case,('sta',),True)
        assert not compile_one(output,10,case,('sta',),True)
        assert fake.call_count == 3
        excluded = ('unrolled', 64)
        with patch.object(guard, 'run_guarded', return_value=('passed','')) as excluded_mock:
            assert compile_one(output,10,excluded,('map','fit'),False)
            assert not compile_one(output,10,excluded,('sta',),True)
            assert excluded_mock.call_count == 2
        stages = json.loads((output/'wallace_64'/'checkpoint.json').read_text())['stages']
        assert stages['map']['status'] == stages['fit']['status'] == 'passed'
        assert stages['sta']['status'] == 'failed'

    print(f'Guard tests passed: preflight refusal, descendant accounting, kernel cap, '
          f'commit and RAM stops, timeout, approval gate, and checkpoint resume. Logs: {root}',flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, help='Fresh folder for the disposable test logs')
    options = parser.parse_args()
    root = options.output or Path(tempfile.mkdtemp(prefix='quartus-guard-test-'))
    if options.output:
        root.mkdir(parents=True)
    verify(root)

