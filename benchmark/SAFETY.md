# Quartus safety and recovery

## Incident

The failed experiment was the registered 64-bit unrolled restoring divider, directory **unrolled_64** under **completion_runs/fit** in the separate Advanced_ALU project. Its Fitter completed at 12:06:57 on 30 November 2026 with 8,261 LEs and one physical pin. Its legacy runner invoked this command in that case directory:

    C:\intelFPGA_lite\22.1std\quartus\bin64\quartus_sta.exe bench -c bench

The STA log starts at 12:06:59 and its timing summary was left empty. Windows Resource Exhaustion Detector event 2004 at 12:11:24 names quartus_sta.exe, PID 20120, and records 51,371,864,064 bytes (47.84 GiB). The event records the process and memory count. The case and command are reconstructed from the incomplete run directory and the legacy driver. The collector preserves the successful fit and records TimeQuest as **resource-limited**, with no frequency, setup slack or execution latency attributed to this attempt.

The separate 128-bit unrolled run reported a Quartus map stack overflow before fitting. Its failure is kept separate from the 64-bit TimeQuest incident.

## Guarded workflow

- Every phase runs under a machine-wide named mutex. An existing Quartus command-line process blocks a new stage. The generated QSF sets NUM_PARALLEL_PROCESSORS to 2 and is checked on resume.
- Processes are created suspended and assigned to a dedicated Windows Job Object before their first instruction. The kernel limits aggregate job commit to 6 GiB. Descendants inherit containment. The guard polls private committed memory by PID and system memory once per second, while listening for kernel memory-limit messages.
- The preflight requires at least 4 GB of available physical RAM. The guard stops the active process tree below 3 GB or above 75% of the live Windows commit limit. Crossing 65% produces a warning. The RAM thresholds use decimal GB and the tree budget uses binary GiB.
- Memory-triggered termination applies only to the Job Object launched for the current stage. A guard error stops the batch. No stage is started if containment cannot be installed. The harness changes no Windows settings.
- Separate map, fit and sta commands write a checkpoint and per-stage logs. Checkpoints are saved before launch and atomically updated when each stage ends. Reusing the same output directory skips completed stages. Failed, resource-limited and interrupted stages stay recorded. Deliberate repeat experiments require a new directory.
- TimeQuest uses one post-fit Slow 1.2 V, 85 °C setup corner and aggregate clock/setup reports. The script requests no detailed timing paths. This is a benchmark timing point, rather than full timing sign-off.
- Timing for any 64-bit or 128-bit combinational case requires case-specific user approval. Map and fit may be selected separately. Use the named approval option only for an explicitly authorized case.

## Commands

From the repository root, use a Windows output directory with a path that excludes ampersands. Set QUARTUS_BIN if Quartus is not installed at the path shown in the incident command.

    python -B benchmark/test_windows_guard.py
    python -B benchmark/run.py --output C:/path/to/guarded-runs --stage map --stage fit divider_8
    python -B benchmark/run.py --output C:/path/to/guarded-runs --stage sta divider_8

The self-test uses a 48 MiB Job Object. It confirms that an actual Python descendant is counted and that Windows rejects a 128 MiB allocation request without committing it. It also exercises refusal, simulated physical/commit thresholds, timeout cleanup, explicit wide-timing approval and no automatic retries. The diagnostic alone may run between 3 and 4 GB of free RAM, with its small cap. The Quartus launch floor remains 4 GB.

## Implementation references

- [Microsoft Win32 Job Objects](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects)
- [Microsoft Win32 job memory limits](https://learn.microsoft.com/en-us/windows/win32/api/winnt/ns-winnt-jobobject_basic_limit_information)
- [Intel timing summary commands](https://cdrdv2-public.intel.com/653789/quartusii_handbook_10_0_1.pdf)

## Read-only review of the old timing flow

The legacy command selected the installed qsta_default_script.tcl. In this installation, its compiler reports run combined setup, hold, recovery and removal analysis, build per-corner summaries, request timing closure recommendations for the default corner, and can generate per-clock worst-path detail. The original 64-bit case QSF lists the benchmark SDC and has no explicit path-report override. In a completed comparison using the same legacy command, divider_16/bench.sta.rpt contains three operating corners and 100 setup plus 100 hold path rows per corner. This is concrete evidence of heavier default reporting and finite path requests. The interrupted 64-bit log does not identify which internal query drove the allocation.

The replacement setup-only script completed on the guarded 8-bit restoring divider. It reported 222.62 MHz restricted Fmax and +5.508 ns setup slack at Slow 1.2 V and 85 °C. The runner permanently excludes unrolled_64 STA even if a wide-case approval is supplied for it. Approval still gates other wide combinational timing cases.

The per-stage checkpoint and restricted stage CSV distinguish the one-second sampled process-tree private peak from the kernel peak job commit. The kernel metric captures shorter peaks and counts job commit. Neither is derived from the virtual-memory figure in a Quartus log.
