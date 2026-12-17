# Corrected TEN STL + optional public core + fork CI

AI-generated execution report for author review. Fresh hosted execution passed.
Source/proof delivered; PR text publication remains blocked on exact-content
human approval. Observed 2026-12-17T03:18Z.

## Identity and exactly three changes

- Fork draft PR: https://github.com/yeelam-gordon/opencv/pull/2
- Base: `96f1c178ca931d3b6880dbd9345d979c3aedc772` (`5.x`).
- Candidate: `d2056fc1ed3d82da3e89bbdd8e6c3fa2d7f91038`.
- Harness: `e6ce0cd6d9e09697d66b9c85b0c1aa3247f23b00`.
- Fresh cohort: https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49955498931
- Actual fork workflow: https://github.com/yeelam-gordon/opencv/actions/runs/49955428939

1. Private TEN STL world PCH, `modules/world/src/stl_pch.hpp` and wiring in
   `modules/world/CMakeLists.txt`: algorithm, cmath, functional, limits, memory,
   mutex, ostream, string, utility, vector. Functional, limits, mutex, ostream,
   utility are the five added beyond the original production five-header
   mechanism. Shared declarations become eligible for one-time PCH parsing;
   measured total and any incremental benefit are separate evidence below.
2. Optional public `opencv2/core.hpp` append to that same PCH:
   `modules/world/CMakeLists.txt`, `CMakeLists.txt`, configuration reference at
   `doc/tutorials/introduction/config_reference/config_reference.markdown`.
   No duplicate PCH; report effective state. Both new switches default OFF;
   existing master must be ON. C, dispatch and individually configured sources
   are excluded; CMake/global and legacy skip controls are retained.
3. Fork CI enablement/scheduling: `.github/workflows/world-pch.yml` and
   `.github/scripts/build-world-pch.ps1` enable both options and use shared N
   plus compiler-server mode. Native installed v143 pin; no unmerged shared
   action, upstream caller change, RM, cgthreads, `/Od` or feature expansion.

Six changed files from base. Scope: `5.x`, native MSVC `opencv_world`, CMake
≥3.16, not clang-cl/modular builds/all OpenCV configurations.

## Primary mandatory combined total — 32.08% lower build wall time

Sequential fresh same-VM ABBA: CI baseline / TEN combined / TEN combined /
CI baseline. n=2 per arm; one VM. No historical percentages are added.

| Order | Source/profile | Native build seconds | Configure seconds (excluded) |
|---|---|---:|---:|
| A1 | Base / original CI policy | 770.8525688 | 150.7087216 |
| B1 | Candidate / TEN + core + scheduling | 516.9728887 | 123.9235511 |
| B2 | Candidate / TEN + core + scheduling | 518.6536884 | 123.3003500 |
| A2 | Base / original CI policy | 753.8132513 | 121.1132855 |
| Median | Original CI policy | **762.33291005** | — |
| Median | TEN + core + scheduling | **517.81328855** | — |

Control median = (A1 + A2)/2. Candidate median = (B1 + B2)/2.
Total saving % = `100 * (1 - candidate_median / control_median)`.
Observed total: **32.07517585512115%**, rounded **32.08%**, a median difference
of **244.51962150 seconds**. This is the complete policy/profile comparison,
not isolated PCH attribution or a sum of historical percentages.

VM: `GitHub Actions 1000012320`, image `20261207.238.1`, **Cobalt200, four
logical CPUs**. Installed v14314.44.35207, native ARM64 MSVC**19.44.35230.0**,
Visual Studio18.12.12412.261. This is not the prior Cobalt100 VM; there is no
cross-VM timing comparison.
No installs/self-hosted/emulated workload. Both arms use the identical selected
23 original workload definitions and native compiler below. Original CI
parallel8/default `/MP` is deliberately not replaced with a serial baseline or
Dinah shared-N policy. Selected workload is not all default OpenCV features.

## Additional bounded FIVE/TEN comparison — small observed difference only

After ABBA on the SAME VM, slots5/6 freshly build FIVE + core + shared-N/CLserver
then TEN + core + shared-N/CLserver. n=1 per arm, exploratory, fixed order.
Only the five added STL includes differ in native source; final TEN source
also has the corresponding documentation update. Core/scheduler/workload and
compiler remain identical. No confounded cross-VM comparison or pooled median.

| Profile | Source | Native build seconds |
|---|---|---:|
| FIVE + core + shared-N/server | `517e3b4fac8c72836a5311a45ac330f5904aa0cc` | 521.7367141 |
| TEN + core + shared-N/server | `d2056fc1ed3d82da3e89bbdd8e6c3fa2d7f91038` | 519.0825660 |

Incremental % = `100 * (1 - TEN_seconds / FIVE_seconds)`; not added to total.
An n1 ordered pair cannot establish a general causal performance benefit.
The TEN observation is 2.6541481 seconds (0.5087140751783847%, rounded0.51%)
lower; that small single-pair difference may be noise/order/cache effects.
Do not claim the added headers have a demonstrated general incremental speedup.

## Freshness and proof requirements

Six initially absent output/temp/install directories; prebuild inventory
excludes only CMake compiler-ID/scratch probes and rejects project objects/PCH.
No restored objects, PCH or compiler caches. Pinned source/download cache and
OS/file caches persist across slots; not a cold-source/download/OS experiment.
Per-slot temp roots isolate outputs equally; no TMP optimization policy is
compared. Native build clock includes PCH construction and all native targets;
configure, INSTALL, version and consumer checks are outside that clock.
Owned-command process guards require no compiler/build-server survival between
slots. Exact argument arrays, wall seconds, projects, binlogs, native command
records, wrappers and inventories are retained by the hosted harness.

All six slots accepted. **1,173 original object paths, six binary names and
7,529 exported symbol names** match. Each PCH-on slot adds exactly one
PCH-builder object and one PCH artifact (`cmake_pch.gch`, the existing GNU-ASM
naming interaction despite actual native MSVC `/Yc`/`/Yu`). Exact TEN wrapper
and conditional public-core inclusion passed; no private precomp.hpp.
Every slot passed INSTALL/version and five installed native operations.
No compiler/build server survived before the first or after any slot.
Export-name parity is not complete ABI or byte-for-byte binary proof.

Retained actual CL command records inspected after execution:

| Slot/target | `/O2` records | `/Od` | `/Yc` | `/Yu` |
|---|---:|---:|---:|---:|
| A1/A2 world (each) | 679 | 0 | 0 | 0 |
| B1/B2 TEN world (each) | 680 | 0 | 1 | 675 |
| Focused FIVE world | 680 | 0 | 1 | 675 |
| Focused TEN world | 680 | 0 | 1 | 675 |
| Every slot's native NEON dispatch | 7 | 0 | 0 | 0 |

Actual baseline `/MP` and generated multiprocess metadata were asserted.
Native default Release optimization retained; no D9002/unknown-option or
C4651/2/3 invalid-PCH warning. This is not a globally warning-free-build claim.
All build/configure/install/version/consumer/native-check processes exit0.

Raw paired artifact:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49955498931/artifacts/17074664267

GitHub-provided artifact digest:
`sha256:0e9f4dfe71d35bfb188f38a9c9a946563adae1943edc3b648a6dea23e9a83cfc`.
No local heavy hashing; raw JSON/records were read in memory.

## Exact performance commands

Run from the isolated harness checkout on genuine hosted `windows-11-arm`:

```powershell
.\ci\ten-core-world-pch-20261217\Paired.ps1
```

For each slot the harness checks out the exact source listed above into one
shared source clone. `$tool.visual_studio_instance` is the uniquely selected
installed Visual Studio instance containing native14.44.35207, recorded in
`installed-compilers.json` and `paired.json`. `$n` is the VM's
`[Environment]::ProcessorCount` (**4**).

Same 23 workload definitions, literally:

```text
-DCMAKE_BUILD_TYPE=Release -DBUILD_opencv_world=ON
-DWITH_ITT=OFF -DWITH_OPENCL=OFF -DWITH_OPENCLAMDBLAS=OFF
-DWITH_OPENCLAMDFFT=OFF -DWITH_OPENCL_D3D11_NV=OFF
-DWITH_DIRECTML=OFF -DWITH_DIRECTX=OFF -DWITH_ADE=OFF
-DWITH_CAROTENE=OFF -DBUILD_opencv_python2=OFF -DBUILD_opencv_python3=OFF
-DWITH_PYTHON=OFF -DBUILD_opencv_python_bindings_generator=OFF
-DBUILD_opencv_python_tests=OFF -DOPENCV_SKIP_PYTHON_LOADER=ON
-DOPENCV_PYTHON_SKIP_DETECTION=ON -DBUILD_PERF_TESTS=OFF -DBUILD_TESTS=OFF
-DPYTHON_EXECUTABLE= -DPYTHON3_EXECUTABLE= -DPYTHON2_EXECUTABLE=
```

Configure both with:

```powershell
cmake -S $source -B $out -G 'Visual Studio 18 2026' -A ARM64 `
  -T 'v143,version=14.44.35207' `
  "-DCMAKE_GENERATOR_INSTANCE=$($tool.visual_studio_instance)" @definitions
```

Baseline adds
`-DENABLE_WORLD_PRECOMPILED_HEADERS=OFF -DOPENCV_WORLD_PCH_INCLUDE_CORE=OFF`.
FIVE and TEN add
`-DENABLE_PRECOMPILED_HEADERS=ON -DENABLE_WORLD_PRECOMPILED_HEADERS=ON -DOPENCV_WORLD_PCH_INCLUDE_CORE=ON`.

Baseline native build (original CI policy):

```powershell
cmake --build $out --config Release --parallel 8 -- /v:normal "/bl:$dest\build.binlog"
```

TEN and focused FIVE native builds (Dinah scheduling profile):

```powershell
cmake --build $out --config Release --parallel $n -- /v:normal `
  /p:MultiProcCL=true "/p:MultiProcMaxCount=$n" `
  /p:EnforceProcessCountAcrossBuilds=true /p:EnableClServerMode=true `
  "/bl:$dest\build.binlog"
```

`CMAKE_BUILD_PARALLEL_LEVEL` equals the explicit project limit in each slot.
No compiler optimization defaults are overridden. INSTALL subsequently uses
`--target INSTALL --parallel $n` with the same arm's native properties; installed
version and consumer checks are logged separately and never counted as builds.

## Exact-head regression and actual fork workflow — passed terminal

```powershell
.\ci\ten-core-world-pch-20261217\Regression.ps1
```

Full-mode regression is a distinct fresh hosted job, not reused paired outputs:
eight ARM64 fresh configurations plus ON→OFF→ON reconfiguration; default-off,
enabled, master-off, CMake-disable, legacy skip, world-off, TEN-only, and
core-without-world-master cases; actual C/custom-setting isolation; 120
generated-input accuracy tests targeted by the existing numerical selections;
installed CMake-package consumer/five native operations; bounded x64 Ninja
generated dispatch proof using real static compiler/SIMD probes only. No x64
workload build/link/runtime or full-platform/test suite claim.

Actual fork source workflow invokes its own current-head
`.github/scripts/build-world-pch.ps1`, not the benchmark harness, builds the
selected world workload and runs native `opencv_version --verbose`.
Actual source workflow49955428939: **completed/success**, final source head
`d2056fc1ed3d82da3e89bbdd8e6c3fa2d7f91038`, job153977744332:
https://github.com/yeelam-gordon/opencv/actions/runs/49955428939/job/153977744332

Full regression: **passed**, all16 groups, exact final source head and harness
as above. Separate hosted VM `GitHub Actions 1000012319`, same image/toolchain
version. Numerical test XML independently read: **31 core +88 imgproc +1
imgcodecs =120**, no failed/skipped cases. Installed consumer exits0 (successful
execution, no stdout). TEN+core wrapper has one STL include and one public-core
include; TEN-only wrapper has one STL include and no core include.
ON→OFF→ON, master/global/legacy/world opt-outs, genuine C and three individual
compiler-setting categories all pass. x64 generated proof:36 dispatch sources
without PCH,244 baseline PCH users,1 creator and1 genuine C source without PCH.

Regression job:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49955498931/job/153977557411

Raw regression artifact:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49955498931/artifacts/17072666795

GitHub-provided artifact digest:
`sha256:6cb7aae10f2cc69a7caa078222de5cfe9df5b9a08acc205e303e7ddefcf4a6c3`.

## Review, credit, scope limits and publication

Independent focused PR Risk Reviewer: static complete, medium confidence,
no causal defect in new includes/macro ordering/eligibility/public-core
composition; applicability refreshed to final doc-only follow-up. This is not
native proof, a dedicated security review or whole-PR approval.

Credit: Dinah's five-STL mechanism at
https://github.com/DinahK-2SO/opencv/pull/4; other-session TEN experiment at
https://github.com/yeelam-gordon/OpenCV-perf-tests/blob/1531dd165581373bb71968b94e752b7eaf319c01/ci/msbuild-stdlib-pch.cmake;
optional public-core extension from closed-unmerged fork PR1. Original Dinah
coauthor and Copilot trailers are preserved. Scheduling PR359 remains separate.

Prior32.36% belongs ONLY to FIVE + core + scheduling at prior517e3b4, preserved
in the historical report; never TEN proof or an additive component claim.
Initial new cohort49955297801 was cancelled before acceptance to correct
stale FIVE documentation; no timing from that run is accepted.

PR2 remains draft. PR1 is closed unmerged with its branch preserved;
upstream31688 remains closed unmerged. No upstream creation/reopen/merge.
Applicable AGENTS.md requires exact-content human approval before editing
existing PR descriptions/comments/replies; AI_POLICY.md requires disclosure
and meaningful human involvement. No GitHub text edits or invented
human commentary/license acknowledgments have been made. Fresh template-
preserving title/body are prepared privately after validation for approval.
One VM/n2 total and n1 incremental cannot establish broad
hardware, toolchain, platform, dependency, arbitrary macro or workload results.
Human effectiveness of proposed description: NOT TESTED.

## Live PR blockers observed 2026-12-17T03:18Z

PR2 open/draft, correct final head/base, MERGEABLE but UNSTABLE, no branch
protection rules in the fork. Official Copilot review6368827218 is historical
at517e3b4, not a new-head approval. Its stale-description finding
4944006431/threadPRRT_kwDOWVFtsc7E6PX7 remains unresolved because the live body
has not been approved/corrected. Fresh proof exists; do not mark the text issue
resolved before the approved body is published. No new comment/review on the
final source head was observed.

Actual final-head fork-native workflow succeeded. Inherited broad PR workflow
49955437021 is **not all green**: Python linter, whitespace, docs source/js/
sphinx/javadoc and branch-classification jobs passed;16 jobs remain queued on
OpenCV-custom labels (e.g. opencv-cn-win, windows-arm64, opencv-cn-lin-x86-64),
not genuine hosted windows-11-arm. No extra cleanup/cancellation or runner
substitution is made. Their infrastructure owners would need authorized,
eligible runners before broader coverage could be claimed.

Readiness checklist workflow49955436356 failed because the unchanged live
body lacks the exact template checklist. The new private body preserves the
template but leaves acknowledgments unchecked; only the human can make their
license assertions and supply meaningful commentary. After exact title/body/
human commentary approval, worker may update existing draft text and refresh
the checklist/review state. This is the concrete remaining publication gate,
not missing source or native proof. No merge or upstream action is authorized.
