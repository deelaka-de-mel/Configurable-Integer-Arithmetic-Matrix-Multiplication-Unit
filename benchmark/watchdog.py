"""Windows experiment containment and memory monitoring. No external dependencies."""
import _winapi
from contextlib import contextmanager
import csv
import ctypes as ct
from ctypes import wintypes as wt
import msvcrt
import os
import subprocess
import time

GIB = 1024**3
MEMORY_LIMIT = 6 * GIB
MIN_AVAILABLE = 3 * GIB
SAMPLE_SECONDS = 2
SIZE = ct.c_size_t
KERNEL = ct.WinDLL('kernel32', use_last_error=True)
PSAPI = ct.WinDLL('psapi', use_last_error=True)


def api(library, name, result, *arguments):
    function = getattr(library, name)
    function.restype = result
    function.argtypes = arguments
    return function


H, D, P = wt.HANDLE, wt.DWORD, ct.c_void_p
create_job = api(KERNEL, 'CreateJobObjectW', H, P, wt.LPCWSTR)
create_mutex = api(KERNEL, 'CreateMutexW', H, P, wt.BOOL, wt.LPCWSTR)
wait_handle = api(KERNEL, 'WaitForSingleObject', D, H, D)
release_mutex = api(KERNEL, 'ReleaseMutex', wt.BOOL, H)
close = api(KERNEL, 'CloseHandle', wt.BOOL, H)
set_job = api(KERNEL, 'SetInformationJobObject', wt.BOOL, H, ct.c_int, P, D)
query_job = api(KERNEL, 'QueryInformationJobObject', wt.BOOL, H, ct.c_int, P, D, P)
assign_job = api(KERNEL, 'AssignProcessToJobObject', wt.BOOL, H, H)
kill_job = api(KERNEL, 'TerminateJobObject', wt.BOOL, H, wt.UINT)
resume = api(KERNEL, 'ResumeThread', D, H)
open_process = api(KERNEL, 'OpenProcess', H, D, wt.BOOL, D)
contains = api(KERNEL, 'IsProcessInJob', wt.BOOL, H, H, P)
performance = api(PSAPI, 'GetPerformanceInfo', wt.BOOL, P, D)
process_memory = api(PSAPI, 'GetProcessMemoryInfo', wt.BOOL, H, P, D)
create_port = api(KERNEL, 'CreateIoCompletionPort', H, H, H, SIZE, D)
get_event = api(KERNEL, 'GetQueuedCompletionStatus', wt.BOOL, H, P, P, P, D)


class Performance(ct.Structure):
    _fields_ = [('cb', D)] + [(name, SIZE) for name in (
        'commit_total', 'commit_limit', 'commit_peak', 'physical_total',
        'physical_available', 'system_cache', 'kernel_total', 'kernel_paged',
        'kernel_nonpaged', 'page_size'
    )] + [('handles', D), ('processes', D), ('threads', D)]


class Basics(ct.Structure):
    _fields_ = [('process_time', ct.c_longlong), ('job_time', ct.c_longlong),
                ('flags', D), ('min_ws', SIZE), ('max_ws', SIZE),
                ('active_limit', D), ('affinity', SIZE), ('priority', D), ('scheduling', D)]


class Extended(ct.Structure):
    _fields_ = [('basic', Basics), ('io_counters', ct.c_ulonglong * 6),
                ('process_limit', SIZE), ('job_limit', SIZE),
                ('peak_process', SIZE), ('peak_job', SIZE)]


class PrivateCounters(ct.Structure):
    _fields_ = [('cb', D), ('page_faults', D), ('counters', SIZE * 8), ('private', SIZE)]


class PortAssociation(ct.Structure):
    _fields_ = [('key', P), ('port', H)]


def require(result):
    if not result:
        raise ct.WinError(ct.get_last_error())
    return result


@contextmanager
def exclusive():
    mutex = require(create_mutex(None, False, r'Global\ArithmeticBenchmarkExperiment'))
    acquired = False
    try:
        state = wait_handle(mutex, 0)
        if state == 258:
            raise RuntimeError('A guarded benchmark or simulation is already running.')
        if state not in (0, 128):
            raise ct.WinError(ct.get_last_error())
        acquired = True
        yield
    finally:
        if acquired:
            release_mutex(mutex)
        close(mutex)


def host_memory():
    metrics = Performance()
    metrics.cb = ct.sizeof(metrics)
    require(performance(ct.byref(metrics), metrics.cb))
    return tuple(getattr(metrics, name)*metrics.page_size for name in
                 ('commit_total', 'commit_limit', 'physical_available'))


def job_members(job):
    slots = 32
    while True:
        class ProcessList(ct.Structure):
            _fields_ = [('assigned', D), ('present', D), ('pids', SIZE * slots)]
        members = ProcessList()
        if query_job(job, 3, ct.byref(members), ct.sizeof(members), None):
            return members.pids[:members.present]
        if ct.get_last_error() != 234:
            raise ct.WinError(ct.get_last_error())
        slots *= 2


def tree_private(job, pids):
    total = 0
    for pid in pids:
        process = open_process(0x1000 | 0x0010, False, pid)
        if not process:
            if pid not in job_members(job):
                continue
            raise ct.WinError(ct.get_last_error())
        try:
            member = wt.BOOL()
            require(contains(process, job, ct.byref(member)))
            if member:
                counters = PrivateCounters()
                counters.cb = ct.sizeof(counters)
                if process_memory(process, ct.byref(counters), counters.cb):
                    total += counters.private
                elif pid in job_members(job):
                    raise ct.WinError(ct.get_last_error())
        finally:
            close(process)
    return total


def memory_reason(committed, limit, available, private, budget=MEMORY_LIMIT):
    if committed * 4 > limit * 3:
        return 'system commit above 75%'
    if available < MIN_AVAILABLE:
        return 'available RAM below 3 GiB'
    if private >= budget:
        return 'process tree reached private-memory budget'
    return ''


def suspended(command, cwd, log):
    with open(os.devnull, 'rb') as null:
        handles = [os.dup(null.fileno()), os.dup(log.fileno())]
        try:
            native = [msvcrt.get_osfhandle(fd) for fd in handles]
            for handle in native:
                os.set_handle_inheritable(handle, True)
            startup = subprocess.STARTUPINFO()
            startup.dwFlags = subprocess.STARTF_USESTDHANDLES
            startup.hStdInput, startup.hStdOutput = native
            startup.hStdError = startup.hStdOutput
            startup.lpAttributeList = {'handle_list': native}
            process, thread, _pid, _tid = _winapi.CreateProcess(
                command[0], subprocess.list2cmdline(command), None, None, True,
                0x00000004 | 0x08000000, None, str(cwd), startup
            )
            return process, thread
        finally:
            for fd in handles:
                os.close(fd)


def run_guarded(command, cwd, log, telemetry, timeout, budget=MEMORY_LIMIT):
    """Run one tool with a preflight, a hard commit limit and sampled aborts."""
    with exclusive():
        system = host_memory()
        telemetry = csv.writer(telemetry)
        telemetry.writerow(('elapsed_s','system_commit_bytes','commit_limit_bytes',
                            'available_physical_bytes','tree_private_bytes','event'))
        reason = memory_reason(*system, 0, budget)
        telemetry.writerow((0, *system, 0, reason or 'preflight'))
        if reason:
            return f'Host memory limited: {reason}'
        job = require(create_job(None, None))
        port = process = thread = None
        try:
            limits = Extended()
            # Kill only this job on handle close; descendants cannot break away.
            limits.basic.flags = 0x2000 | 0x0200
            limits.job_limit = budget
            require(set_job(job, 9, ct.byref(limits), ct.sizeof(limits)))
            port = require(create_port(H(-1), None, 0, 1))
            binding = PortAssociation(1, port)
            require(set_job(job, 7, ct.byref(binding), ct.sizeof(binding)))
            process, thread = suspended(command, cwd, log)
            try:
                require(assign_job(job, process))
            except BaseException:
                _winapi.TerminateProcess(process, 1)
                raise
            if resume(thread) == 0xffffffff:
                raise ct.WinError(ct.get_last_error())

            began = time.monotonic()
            next_sample = began
            while True:
                now = time.monotonic()
                if now >= next_sample:
                    pids = job_members(job)
                    system = host_memory()
                    private = tree_private(job, pids)
                    reason = memory_reason(*system, private, budget)
                    telemetry.writerow((round(now-began,3), *system, private, reason or 'sample'))
                    if reason:
                        require(kill_job(job, 1))
                        return f'Host memory limited: {reason}'
                    if not pids:
                        return f'Exit {_winapi.GetExitCodeProcess(process)}'
                    next_sample = now + SAMPLE_SECONDS
                if now - began >= timeout:
                    require(kill_job(job, 1))
                    return 'Timeout'
                wait_ms = max(0, int(1000 * min(next_sample-now, timeout-(now-began))))
                message, key, payload = D(), SIZE(), P()
                received = get_event(port, ct.byref(message), ct.byref(key), ct.byref(payload), wait_ms)
                if received and message.value == 10:  # JOB_OBJECT_MSG_JOB_MEMORY_LIMIT
                    telemetry.writerow((round(time.monotonic()-began,3), *host_memory(),
                                        tree_private(job, job_members(job)), 'kernel commit limit'))
                    require(kill_job(job, 1))
                    return 'Host memory limited: kernel rejected a process-tree allocation'
                if not received and ct.get_last_error() != 258:
                    raise ct.WinError(ct.get_last_error())
        finally:
            close(job)
            for handle in (process, thread, port):
                if handle:
                    close(handle)
