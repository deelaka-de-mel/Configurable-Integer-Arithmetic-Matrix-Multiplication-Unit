"""Exercise watchdog paths with sleeping Python children and bounded allocations."""
import csv
from pathlib import Path
import subprocess
import sys
import tempfile

from watchdog import GIB, exclusive, memory_reason, run_guarded


def main():
    assert memory_reason(76,100,3*GIB,0) == 'system commit above 75%'
    assert memory_reason(75,100,3*GIB-1,0) == 'available RAM below 3 GiB'
    assert memory_reason(75,100,3*GIB,6*GIB) == 'process tree reached private-memory budget'
    assert not memory_reason(75,100,3*GIB,6*GIB-1)
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        def run(label, code, timeout, budget=6*GIB):
            with (root/f'{label}.log').open('w') as log, \
                 (root/f'{label}.csv').open('w', newline='', buffering=1) as telemetry:
                result = run_guarded([sys.executable,'-c',code],root,log,telemetry,timeout,budget)
            samples = list(csv.DictReader((root/f'{label}.csv').open()))
            return result, samples

        with exclusive():
            other = subprocess.run([sys.executable, '-B', '-c',
                'from watchdog import exclusive\nwith exclusive(): pass'],
                cwd=Path(__file__).resolve().parent, capture_output=True, text=True)
            assert other.returncode and 'already running' in other.stderr, other.stderr

        result, samples = run('small','import time; data=bytearray(4*1024**2); time.sleep(2.2)',10)
        assert result=='Exit 0', result
        assert any(float(row['elapsed_s'])>=1.9 and int(row['tree_private_bytes'])>0 for row in samples)

        sentinel = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(30)'])
        try:
            code = ('import subprocess,sys,time; from pathlib import Path; '
                    'p=subprocess.Popen([sys.executable,"-c","import time; time.sleep(20)"]); '
                    'Path("child.pid").write_text(str(p.pid)); time.sleep(20)')
            result, _ = run('timeout',code,3)
            assert result=='Timeout', result
            import _winapi
            pid = int((root/'child.pid').read_text())
            try:
                handle = _winapi.OpenProcess(0x100000,False,pid)
            except OSError as error:
                assert error.winerror == 87, error
            else:
                try:
                    assert _winapi.WaitForSingleObject(handle,2000)==0
                finally:
                    _winapi.CloseHandle(handle)
            assert sentinel.poll() is None
        finally:
            sentinel.terminate()
            sentinel.wait()

        code = ('import subprocess,sys,time; '
                'p=subprocess.Popen([sys.executable,"-c",'
                '"import time; data=bytearray(96*1024**2); time.sleep(3)"]); '
                'time.sleep(5)')
        result, _ = run('memory', code, 12, 80*1024**2)
        assert result.startswith('Host memory limited: kernel rejected'), result
    print('PASS: thresholds, samples, exclusive access, tree-only timeout, kernel memory limit')


if __name__ == '__main__':
    main()
