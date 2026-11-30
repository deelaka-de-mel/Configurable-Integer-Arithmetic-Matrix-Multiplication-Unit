"""Fail-closed Windows process-tree containment for benchmark stages."""
import ctypes as ct
from ctypes import wintypes as wt
from contextlib import contextmanager
from datetime import datetime, timezone
import json
import msvcrt
import os
import subprocess
import time

GIB = 1024**3
BUDGET = 6 * GIB
START_FREE = 4_000_000_000
STOP_FREE = 3_000_000_000
WARN_COMMIT = 0.65
STOP_COMMIT = 0.75
SIZE = ct.c_size_t
HANDLE = wt.HANDLE
DWORD = wt.DWORD

kernel = ct.WinDLL('kernel32', use_last_error=True)
psapi = ct.WinDLL('psapi', use_last_error=True)


def api(dll, name, result, *parameters):
    fn = getattr(dll, name)
    fn.restype = result
    fn.argtypes = parameters
    return fn


class Performance(ct.Structure):
    _fields_ = [('size', DWORD)] + [(name, SIZE) for name in (
        'commit', 'limit', 'commit_peak', 'physical', 'available', 'cache',
        'kernel_total', 'kernel_paged', 'kernel_nonpaged', 'page_size',
    )] + [('handles', DWORD), ('processes', DWORD), ('threads', DWORD)]


class Counters(ct.Structure):
    _fields_ = [('size', DWORD), ('faults', DWORD)] + [(name, SIZE) for name in (
        'peak_working_set', 'working_set', 'peak_paged', 'paged', 'peak_nonpaged',
        'nonpaged', 'pagefile', 'peak_pagefile', 'private',
    )]


class BasicLimits(ct.Structure):
    _fields_ = [('process_time', ct.c_int64), ('job_time', ct.c_int64), ('flags', DWORD),
                ('working_min', SIZE), ('working_max', SIZE), ('active_limit', DWORD),
                ('affinity', SIZE), ('priority', DWORD), ('scheduling', DWORD)]


class ExtendedLimits(ct.Structure):
    _fields_ = [('basic', BasicLimits), ('io', ct.c_uint64 * 6),
                ('process_limit', SIZE), ('job_limit', SIZE),
                ('process_peak', SIZE), ('job_peak', SIZE)]


class PortAssociation(ct.Structure):
    _fields_ = [('key', ct.c_void_p), ('port', HANDLE)]


class Startup(ct.Structure):
    _fields_ = [('size', DWORD), ('reserved', wt.LPWSTR), ('desktop', wt.LPWSTR),
                ('title', wt.LPWSTR)] + [(name, DWORD) for name in (
                    'x', 'y', 'width', 'height', 'x_chars', 'y_chars', 'fill', 'flags',
                )] + [('show', wt.WORD), ('reserved_bytes', wt.WORD), ('reserved2', ct.c_void_p),
                      ('stdin', HANDLE), ('stdout', HANDLE), ('stderr', HANDLE)]


class Child(ct.Structure):
    _fields_ = [('process', HANDLE), ('thread', HANDLE), ('pid', DWORD), ('tid', DWORD)]


class ProcessEntry(ct.Structure):
    _fields_ = [('size', DWORD), ('usage', DWORD), ('pid', DWORD), ('heap', SIZE),
                ('module', DWORD), ('threads', DWORD), ('parent', DWORD), ('priority', wt.LONG),
                ('flags', DWORD), ('exe', wt.WCHAR * 260)]


create_job = api(kernel, 'CreateJobObjectW', HANDLE, ct.c_void_p, wt.LPCWSTR)
set_job = api(kernel, 'SetInformationJobObject', wt.BOOL, HANDLE, ct.c_int, ct.c_void_p, DWORD)
query_job = api(kernel, 'QueryInformationJobObject', wt.BOOL, HANDLE, ct.c_int, ct.c_void_p, DWORD, ct.c_void_p)
assign_job = api(kernel, 'AssignProcessToJobObject', wt.BOOL, HANDLE, HANDLE)
in_job = api(kernel, 'IsProcessInJob', wt.BOOL, HANDLE, HANDLE, ct.POINTER(wt.BOOL))
kill_job = api(kernel, 'TerminateJobObject', wt.BOOL, HANDLE, wt.UINT)
close = api(kernel, 'CloseHandle', wt.BOOL, HANDLE)
create_mutex = api(kernel, 'CreateMutexW', HANDLE, ct.c_void_p, wt.BOOL, wt.LPCWSTR)
release_mutex = api(kernel, 'ReleaseMutex', wt.BOOL, HANDLE)
wait = api(kernel, 'WaitForSingleObject', DWORD, HANDLE, DWORD)
create_port = api(kernel, 'CreateIoCompletionPort', HANDLE, HANDLE, HANDLE, SIZE, DWORD)
get_event = api(kernel, 'GetQueuedCompletionStatus', wt.BOOL, HANDLE, ct.POINTER(DWORD),
                ct.POINTER(SIZE), ct.POINTER(ct.c_void_p), DWORD)
create_process = api(kernel, 'CreateProcessW', wt.BOOL, wt.LPCWSTR, wt.LPWSTR,
                     ct.c_void_p, ct.c_void_p, wt.BOOL, DWORD, ct.c_void_p, wt.LPCWSTR,
                     ct.POINTER(Startup), ct.POINTER(Child))
resume_thread = api(kernel, 'ResumeThread', DWORD, HANDLE)
terminate_process = api(kernel, 'TerminateProcess', wt.BOOL, HANDLE, wt.UINT)
get_exit = api(kernel, 'GetExitCodeProcess', wt.BOOL, HANDLE, ct.POINTER(DWORD))
open_process = api(kernel, 'OpenProcess', HANDLE, DWORD, wt.BOOL, DWORD)
performance = api(psapi, 'GetPerformanceInfo', wt.BOOL, ct.POINTER(Performance), DWORD)
memory = api(psapi, 'GetProcessMemoryInfo', wt.BOOL, HANDLE, ct.POINTER(Counters), DWORD)
snapshot = api(kernel, 'CreateToolhelp32Snapshot', HANDLE, DWORD, DWORD)
first_process = api(kernel, 'Process32FirstW', wt.BOOL, HANDLE, ct.POINTER(ProcessEntry))
next_process = api(kernel, 'Process32NextW', wt.BOOL, HANDLE, ct.POINTER(ProcessEntry))
INVALID = ct.c_void_p(-1).value


def checked(ok):
    if not ok:
        raise ct.WinError(ct.get_last_error())
    return ok


@contextmanager
def quartus_lock():
    """Serialize guarded invocations, including runners with different output roots."""
    mutex = checked(create_mutex(None, False, r'Global\ArithmeticQuartusBenchmarkGuardV1'))
    owned = False
    try:
        state = wait(mutex, 0)
        owned = state in (0, 0x80)  # A normal or abandoned mutex is acquired.
        if not owned:
            raise RuntimeError('Another guarded benchmark owns the Quartus lock.')
        yield
    finally:
        if owned:
            release_mutex(mutex)
        close(mutex)


def active_quartus():
    processes = snapshot(2, 0)  # TH32CS_SNAPPROCESS
    if processes == INVALID:
        raise ct.WinError(ct.get_last_error())
    try:
        entry = ProcessEntry()
        entry.size = ct.sizeof(entry)
        checked(first_process(processes, ct.byref(entry)))
        names = []
        while True:
            exe = entry.exe.lower()
            if exe.startswith('quartus_') and exe not in ('quartus_gui.exe',):
                names.append((entry.pid, exe))
            if not next_process(processes, ct.byref(entry)):
                if ct.get_last_error() != 18:  # ERROR_NO_MORE_FILES
                    raise ct.WinError(ct.get_last_error())
                return names
    finally:
        close(processes)


def system_memory():
    sample = Performance()
    sample.size = ct.sizeof(sample)
    checked(performance(ct.byref(sample), sample.size))
    if not sample.limit or not sample.page_size:
        raise RuntimeError('Windows did not report a usable commit limit.')
    return {
        'available_bytes': sample.available * sample.page_size,
        'commit_bytes': sample.commit * sample.page_size,
        'commit_limit_bytes': sample.limit * sample.page_size,
        'commit_fraction': sample.commit / sample.limit,
    }


def pressure(sample, *, starting=False):
    if sample['available_bytes'] < (START_FREE if starting else STOP_FREE):
        return 'physical-memory'
    if sample['commit_fraction'] > STOP_COMMIT:
        return 'system-commit'
    return None


def pids(job):
    capacity = 16
    while True:
        class ProcessList(ct.Structure):
            _fields_ = [('assigned', DWORD), ('length', DWORD), ('ids', SIZE * capacity)]

        ids = ProcessList()
        if query_job(job, 3, ct.byref(ids), ct.sizeof(ids), None):
            return list(ids.ids[:ids.length])
        if ct.get_last_error() != 234:  # ERROR_MORE_DATA
            raise ct.WinError(ct.get_last_error())
        capacity *= 2


def tree_sample(job):
    members = {}
    for pid in pids(job):
        process = open_process(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not process:
            if pid in pids(job):
                raise RuntimeError(f'Cannot read active job process {pid}.')
            continue
        try:
            member = wt.BOOL()
            checked(in_job(process, job, ct.byref(member)))
            if not member.value:
                continue  # The original member exited and Windows reused the PID.
            counters = Counters()
            counters.size = ct.sizeof(counters)
            if memory(process, ct.byref(counters), counters.size):
                members[pid] = counters.private
            elif wait(process, 0) != 0:
                raise ct.WinError(ct.get_last_error())
        finally:
            close(process)
    return members


def emit(events, event, **fields):
    entry = {'time_utc': datetime.now(timezone.utc).isoformat(), 'event': event, **fields}
    events.write(json.dumps(entry) + '\n')
    events.flush()


def stop_tree(job, events, reason, code):
    checked(kill_job(job, code))
    deadline = time.monotonic() + 5
    while pids(job):
        if time.monotonic() >= deadline:
            raise RuntimeError('The terminated Job Object still has members.')
        time.sleep(0.05)
    emit(events, 'terminated', reason=reason, remaining_processes=0)


def create_suspended(command, cwd, output, null):
    handles = [msvcrt.get_osfhandle(stream.fileno()) for stream in (output, null)]
    startup = Startup()
    startup.size = ct.sizeof(startup)
    startup.flags = 0x100  # STARTF_USESTDHANDLES
    startup.stdout = startup.stderr = handles[0]
    startup.stdin = handles[1]
    child = Child()
    try:
        for handle in handles:
            os.set_handle_inheritable(handle, True)
        arguments = ct.create_unicode_buffer(subprocess.list2cmdline(command))
        checked(create_process(command[0], arguments, None, None, True, 0x08000004,
                               None, str(cwd), ct.byref(startup), ct.byref(child)))
    finally:
        for handle in handles:
            os.set_handle_inheritable(handle, False)
    return child


def run_guarded(command, cwd, output, events, timeout, *, budget=BUDGET):
    """Caller owns quartus_lock. An OS limit and kill-on-close guard precede execution."""
    before = system_memory()
    emit(events, 'preflight', command=command, cwd=str(cwd), budget_bytes=budget, **before)
    if before['commit_fraction'] > WARN_COMMIT:
        print(f'Warning: Windows commit is {before["commit_fraction"]:.1%} of its limit.', flush=True)
        emit(events, 'system-commit-warning', **before)
    if reason := pressure(before, starting=True):
        emit(events, 'refused', reason=reason)
        return 'resource-limited', reason

    job = checked(create_job(None, None))
    port, child = None, None
    assigned = False
    try:
        limits = ExtendedLimits()
        limits.basic.flags = 0x2000 | 0x0200  # KILL_ON_JOB_CLOSE | JOB_MEMORY
        limits.job_limit = budget
        checked(set_job(job, 9, ct.byref(limits), ct.sizeof(limits)))  # ExtendedLimitInformation
        port = checked(create_port(INVALID, None, 0, 1))
        binding = PortAssociation(1, port)
        checked(set_job(job, 7, ct.byref(binding), ct.sizeof(binding)))
        with open(os.devnull, 'rb') as null:
            child = create_suspended(command, cwd, output, null)
        checked(assign_job(job, child.process))
        assigned = True
        latest = system_memory()
        if latest['commit_fraction'] > WARN_COMMIT and before['commit_fraction'] <= WARN_COMMIT:
            print(f'Warning: Windows commit is {latest["commit_fraction"]:.1%} of its limit.', flush=True)
            emit(events, 'system-commit-warning', **latest)
        if reason := pressure(latest, starting=True):
            emit(events, 'refused', reason=reason, **latest)
            return 'resource-limited', reason
        emit(events, 'started', pid=child.pid, hard_job_limit_bytes=budget)
        if resume_thread(child.thread) == 0xFFFFFFFF:
            raise ct.WinError(ct.get_last_error())

        deadline = time.monotonic() + timeout
        next_sample = time.monotonic()
        warned = latest['commit_fraction'] > WARN_COMMIT
        exhausted = None
        while True:
            now = time.monotonic()
            if now >= next_sample:
                current = system_memory()
                members = tree_sample(job)
                private = sum(members.values())
                checked(query_job(job, 9, ct.byref(limits), ct.sizeof(limits), None))
                emit(events, 'sample', tree_private_bytes=private, processes=members,
                     peak_job_commit_bytes=limits.job_peak, **current)
                high = current['commit_fraction'] > WARN_COMMIT
                if high and not warned:
                    print(f'Warning: Windows commit is {current["commit_fraction"]:.1%} of its limit.', flush=True)
                    emit(events, 'system-commit-warning', **current)
                warned = high
                exhausted = pressure(current)
                if private >= budget or limits.job_peak >= budget:
                    exhausted = 'tree-private-commit'
                if exhausted or not pids(job):
                    break
                next_sample += 1
                if next_sample <= now:
                    next_sample = now + 1
            if now >= deadline:
                stop_tree(job, events, 'timeout', 124)
                return 'timeout', 'stage time limit'

            message, key, value = DWORD(), SIZE(), ct.c_void_p()
            delay = max(0, min(next_sample, deadline) - time.monotonic())
            notified = get_event(port, ct.byref(message), ct.byref(key), ct.byref(value), int(delay * 1000) + 1)
            if not notified and ct.get_last_error() != 258:
                raise ct.WinError(ct.get_last_error())
            if notified and message.value == 10:  # JOB_OBJECT_MSG_JOB_MEMORY_LIMIT
                exhausted = 'job-memory-limit'
                break
            if notified and message.value == 4:  # JOB_OBJECT_MSG_ACTIVE_PROCESS_ZERO
                next_sample = time.monotonic()

        if exhausted:
            stop_tree(job, events, exhausted, 125)
            return 'resource-limited', exhausted

        if wait(child.process, 5000) != 0:
            raise RuntimeError('The root process did not exit after the job became empty.')
        code = DWORD()
        checked(get_exit(child.process, ct.byref(code)))
        emit(events, 'exited', exit_code=code.value, peak_job_commit_bytes=limits.job_peak)
        if code.value in (0xC0000017, 0xC000012D, 1455):
            return 'resource-limited', f'Windows memory error {code.value:#x}'
        return ('passed', '') if not code.value else ('failed', f'exit code {code.value:#x}')
    finally:
        if child and not assigned:
            terminate_process(child.process, 125)  # Only this newly created suspended process.
        close(job)  # Terminates any surviving members, including descendants.
        if child:
            close(child.thread)
            close(child.process)
        if port:
            close(port)
