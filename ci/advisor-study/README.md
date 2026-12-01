# Manual full OpenCV ARM64 parameter experiment

This branch-only manual experiment reuses the already registered
`hosted-arm-storage.yml` dispatch path. The default branch and its existing
workflows are unchanged. Standard `windows-11-arm` availability was verified in
the official GitHub-hosted runner reference on 2026-12-01.

Workload: main OpenCV `db0380a7a0f76c4bd44fd1a21ebca5c1b072b402`.
Baseline configuration and parallelism reproduce `OCV-PR-Windows.yaml` at
opencv/ci-gha-workflow `26e5e9767c2278b18eec51763a1a85de7a44cfc3`:
`-A ARM64 -DCL_Z_OPTION=/Z7 -DBUILD_EXAMPLES=ON
-DOPENCV_ENABLE_NONFREE=ON -DCMAKE_BUILD_TYPE=Release -DWITH_OPENCL=OFF`;
`cmake --build <new-dir> --config Release`, parallel-level environment 8,
OpenCV default /MP. The installed VS2026 generator is used, not the production
self-hosted VS2022 machine. No contrib, reduced BUILD_LIST, source modifications,
custom PCH, disabled tests/perf/examples, or restored compiler caches.
Production optional dependencies/Python provisioning are not reproduced;
configure logs and caches record actual detected features.

Predeclared order: ci/advisor/server/threaded/combined, then reverse.
Each observation configures a previously absent directory, resolves parameters
against its own ALL_BUILD.vcxproj Release|ARM64 project traversal with CMake's selected MSBuild path,
then builds sequentially. Candidates clear the parallel-level environment and
pass the resolver's exact Parameters array via CMake native arguments.
Server adds EnableClServerMode=true; threaded adds /mt; combined adds both.
/mt rows are explicitly unsupported if that installed engine's help lacks /mt.
No replacement MSBuild is installed. No extra native flags are added.
VS2026 CMake generates .slnx, unsupported by this advisor; the generated default
ALL_BUILD entrypoint and its ProjectReference closure are analyzed instead.
The selected engine is identified from a separate minimal ZERO_CHECK verbose
probe (outside all timed output directories), with matching generator instance
verified for every fresh configuration. It is not guessed from a nonexistent
CMakeCache command entry. Owned descendant PIDs are tracked while commands run;
surviving owned nodes are cleaned outside timing without changing reuse flags.

Space-free process TEMP/TMP is constant across all cases. Configuration and
analysis are outside the build timer; object/PCH/compiler work is inside.
Output inventory precedes deletion to limit hosted disk usage; only text
evidence is uploaded, including failures. Configure probe objects are separately
identified; project output objects must be absent before build. The shared
download/source cache and OS page cache are not claimed cold.

Successful builds run bounded version/core/imgproc smoke checks, require nonzero
passing tests, and preserve XML results. Two observations are a noisy hosted
screen, not a significance claim; never pool these times with local runs or
compute speedups for failed cases.

The three self-contained advisor code files are user-authorized source for this
public experiment, reviewed for embedded credentials and external private paths;
no credentials, local study data, or unrelated files are copied.

## Single-dispatch outcome

[Run 46548573785](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/46548573785)
at commit `f9969b87a0b20d4430cc8df53d3adb2645b9441e` **failed**.
The standard ARM64 runner was assigned and the first baseline build ran, but
there is no accepted full-build/smoke result. Only configure commands are
retained for later observations. Artifact upload and checkout post-cleanup
failed without causal diagnostic text; the artifacts API reports zero artifacts.
The cause is unproven. No retries were dispatched, and no before/after speedup
is supported. The benchmark step's success does not establish build success.

The retained console spans approximately 234 seconds configure, 336 seconds
between configure output and build invocation, and 1180 seconds for build
invocation through its tail output. These are **not** accepted stopwatch
measurements. The prebuild gap includes resolver overhead; this original
harness lacks a dedicated resolver stopwatch. Exact resolver/build records,
graph counts, compiler version, exit codes, inventory, and smoke XML were lost
with the failed artifact upload. Any future explicitly authorized experiment
must emit these records directly to the console as well as artifacts, measure
resolver time separately, and diagnose the native-process/upload failure
before drawing performance conclusions.

## Repaired experiment (separate authorized dispatch)

The original run is preserved. Its logs and REST check records contain no
causal compiler/provider error; the exact native failure remains unknown.
Verified harness defects were fail-open aggregate status, omission of exact
native exit codes and failure diagnostics from console, and omission of a
dedicated resolver stopwatch. The previous PID/creation-time sampling cleanup
was also replaced rather than relying on sampled ancestry and PID reuse.

The repair launches each native command suspended, assigns it to a private
Windows job before resuming, and closes only that job after timing. It changes
no command arguments, compiler limits, node-reuse flags, or advisor heuristic.
Owned surviving descendants are waited outside the build clock. Focused
PowerShell-only fixtures check argument preservation, stdout/stderr, exact
success/failure/timeout codes, descendant cleanup without affecting the caller,
fail-closed cohort status, and same-evaluation report capture. No local native
benchmark is used.

All five cases and the ten-observation counterbalanced order remain present.
Each observation records `ConfigureSeconds`, `AdvisorSeconds`, `BuildSeconds`,
and `EndToEndSeconds` through completion of the build command wrapper.
`ConfigureAdvisorBuildSeconds` is the sum of those three timed stages.
`ProductionStageSeconds` excludes diagnostic advisor evaluation for the CI
baseline (production would not resolve a plan), and includes advisor evaluation
for candidates. End-to-end clock also includes prebuild checks, tool queries,
logging, and owned-process cleanup; build clock excludes those operations.
The resolver itself is unchanged: dot-sourcing in an isolated function captures
its existing full report without a second graph evaluation.

Exact exit codes (decimal and hexadecimal), elapsed seconds, selected engine,
observed compiler version, CPU/graph counts, memory/disk snapshots, failure
lines and observation JSON are emitted directly into Actions logs as well as
saved as text artifacts. Any failed observation fails the experiment step.
A separate preflight text artifact is uploaded before the workload to
distinguish initial artifact-service/Node availability from later failures.
One repaired run is authorized because the harness changed and fixtures pass;
it is not an unchanged automatic retry or a completed performance claim.
