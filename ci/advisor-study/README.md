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

## Repaired run finished: compiler-blocked, not a performance result

[Run 46554303413](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/46554303413)
executed `d1d69d62e4272f7fccdfbbb0d9baba1ee5d4291b` and completed all ten
predeclared observations within 5h 11m 41s. All ten full builds returned exit 1
with **MSVC C1001**, STL `utility(144)`, ARM64 compiler
`disencode.cpp:3228`, in `opencv_test_core.vcxproj`.
The corrected benchmark step fails closed; final artifact upload and checkout
cleanup both succeed. No full build or smoke passed, and no CI baseline,
speedup or successful-build performance claim is accepted.

[Full text evidence artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/46554303413/artifacts/15459758101)
contains exact commands, reports, per-command exit/timing records, caches,
compiler text, complete failed-build logs and output inventories, with no binaries.

Seconds below are failed-build costs, observation 1 / 2:

| Case | Failed build wall | Resolver | Configure + resolver + build |
|---|---:|---:|---:|
| CI defaults | 1238.088 / 1223.772 | 339.254 / 342.777 | 1830.441 / 1795.887 |
| Exact advisor | 1303.134 / 1277.264 | 352.601 / 351.355 | 1887.402 / 1858.193 |
| Advisor + server | 1244.853 / 1220.659 | 348.998 / 349.672 | 1827.792 / 1800.247 |
| Advisor + `/mt` | 1383.319 / 1405.730 | 346.516 / 341.041 | 1958.896 / 1977.741 |
| Combined | 1240.516 / 1250.004 | 347.297 / 353.430 | 1821.049 / 1833.499 |

Baseline includes diagnostic resolver time above; production baseline
configure + build alone is 1491.187 / 1453.111 seconds. This does not make
failed builds comparable performance observations.

Observed tools: CMake 4.5.1, PowerShell 7.6.10, native ARM64 MSBuild
18.12.3.55912, MSVC 19.52.37029.0 in toolset directory 14.52.37025.
Runner: Cobalt 100, four logical/process-visible CPUs, approximately 16 GiB RAM,
Windows 11 Enterprise 10.0.26200, image 20261123.225.2.
Selected engine help advertises experimental `/mt`; threaded/combined cases
were attempted, not skipped. No requested-switch rejection was found.

Each fresh ALL_BUILD traversal reports 352 project instances, width 310,
depth 11, 2159 active translation units and overlap bound 876, independently
resolving `/m:4 /p:CL_MP=true /p:UseMultiToolTask=true
/p:EnforceProcessCountAcrossBuilds=true /p:MultiProcMaxCount=4`.
All configurations/graphs/tools match within CI. Java wrappers are enabled;
Python 3.13.17 is used for scripts but Python bindings lack development
libraries/headers. No contrib; do not pool with the separate local v143 cohort.
Prebuild project objects are zero (two identified compiler-ID probes excluded).
Partial object counts vary and every inventory lacks `opencv_test_core.exe`;
completed-output parity and smoke validation therefore fail.

Confidence is high for this compiler blocker and the absence of an accepted
CI performance result. The original run's silent upload/native failure cause
remains unproved; successful repaired uploads do not retrospectively prove it.
No additional run is dispatched.

## Separately authorized installed-v143 repair

After the reproduced 19.52 C1001, the owner authorized one fresh cohort using
an already-installed released compiler matching the passing local 19.44 family.
The official software inventory pinned to the actually observed image
`20261123.225.2` lists `Microsoft.VisualStudio.Component.VC.14.44.17.14.ARM64`:
https://github.com/actions/runner-images/blob/win11-vs2026-arm64/20261123.225/images/windows/Windows11-VS2026-Arm64-Readme.md

Preflight now enumerates all installed MSVC directories in stable VS18
instances, records compiler file versions and PE architectures, and accepts
only an existing native ARM64 14.44 / compiler 19.44 installation. Its exact
installed directory is pinned with `-T v143,version=<installed-14.44-patch>`
and matching generator instance **identically for every observation and probe**.
The first generated compiler file must independently confirm that exact
compiler path and the 19.44 family before any workload build. If unavailable
or mismatched, the inventory is uploaded and no workload build runs. No tool
is downloaded, installed or replaced; no source, optimization, test/perf/example
or other workload flag changes.

CI-default observations **never invoke the advisor**: `AdvisorSeconds=0` and
`advisor_invoked=false`. Their comparable stage cost is configure + build.
Candidates still resolve their own fresh ALL_BUILD graph, record exact
resolver overhead, and report configure + resolver + build separately from
native build time. All five cases, conditional `/mt`, combined case, default
CI parallel level 8 / OpenCV /MP and the counterbalanced order remain.

The first full CI-default build **and** version/core/imgproc smoke are a
mandatory gate. Configure, build, smoke or harness failure at this gate skips
all remaining nine observations without configuring/building them, fails the
benchmark step and immediately proceeds to the existing always-upload action.
Nonzero passing smoke tests are required, not just a nonempty XML test count.
The focused suite now has 29 assertions, including installed-compiler
selection/rejection and configure/build/smoke baseline-failure skip behavior.
All previous failed runs, evidence and their original timing definitions are
preserved; this is a new, explicit toolchain cohort, not pooled with them.
