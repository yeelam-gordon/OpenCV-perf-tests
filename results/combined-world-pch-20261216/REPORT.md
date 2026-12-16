# Combined 5.x MSVC world PCH + fork CI adoption

AI-generated execution report for human review. Fork-only; no merge.

## Candidate and scope

- Source base: `96f1c178ca931d3b6880dbd9345d979c3aedc772`.
- Combined candidate: `517e3b4fac8c72836a5311a45ac330f5904aa0cc`.
- Destination: https://github.com/yeelam-gordon/opencv/pull/2
- Six changed files: `CMakeLists.txt`, `modules/world/CMakeLists.txt`,
  `modules/world/src/stl_pch.hpp`,
  `doc/tutorials/introduction/config_reference/config_reference.markdown`,
  `.github/workflows/world-pch.yml`, `.github/scripts/build-world-pch.ps1`.
- Exactly three logical changes: baseline five-STL native world PCH, optional
  public-core extension to the same PCH, fork-native CI activation plus shared
  project/compiler budget and compiler-server recipe.
- 5.x native MSVC world only. World means combined library, not every build.
  Both new switches default OFF; existing master and disable/skip controls stay.
- No local native validation. No installations, self-hosted runners, RM,
  cgthreads, `/Od` or candidate-only feature disabling.

## Fresh total result: 32.36% lower build wall time

**1172.73126605 → 793.24848165 seconds median**, saving
**32.35888693222755%**, n=2 per arm on one genuine hosted four-CPU
Cobalt 100 Windows 11 ARM64 VM. Exact source scope: the 5.x combined world
candidate above, not OpenCV 4.10 or modular builds.

Accepted fresh sequential same-VM ABBA cohort, completed/success:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49774055399

Harness `1eb2e880118ec06b3f4631d54705305cfb6e1320`,
runner `GitHub Actions 1000012250`, image `20261207.238.1`.

| Order | Profile | Build seconds | Configure seconds (excluded) |
|---|---|---:|---:|
| A1 | CI baseline | 1175.7175720 | 258.6856764 |
| B1 | Complete combined | 793.4133028 | 184.9246281 |
| B2 | Complete combined | 793.0836605 | 187.6556505 |
| A2 | CI baseline | 1169.7449601 | 182.2700877 |
| Median | CI baseline | 1172.73126605 | — |
| Median | Complete combined | 793.24848165 | — |

Baseline is the actual CI scheduling policy, `--parallel 8` and default `/MP`,
PCH OFF, on a four-CPU hosted runner. Candidate enables five-STL-plus-public-core
PCH and `--parallel N`, `MultiProcCL=true`, `MultiProcMaxCount=N`,
`EnforceProcessCountAcrossBuilds=true`, `EnableClServerMode=true`.
Both keep the same existing 23 world workload definitions and installed
v143 14.44.35207 / native ARM64 MSVC 19.44.35230.0.
This selected world workload is not a claim about all default OpenCV features.
Build includes PCH creation; configure, install and native checks are separate.
Four initially absent output trees, no object/PCH reuse; source/download/OS caches
may persist. ABBA, n=2 per arm on one VM. No pooling with prior studies.

`total saving % = 100 * (1 - combined median seconds / baseline median seconds)`.

All four observations were accepted; all source/toolchain/freshness/process
guards passed. All **1173 original object paths**, **six binary names**, and
**7529 exported symbol names** matched across arms. Candidate adds exactly one
PCH-builder object and one PCH artifact, `cmake_pch.gch` (an existing CMake ASM
naming quirk; actual native MSVC `/Yc` and `/Yu` prove its role).
Generated wrappers contain exactly one five-STL wrapper and one public-core
include, no module-private prefix. Baseline actual `/MP` and candidate native
PCH commands are retained with generated project files and binlogs. All four
INSTALL, installed version and five native-operation checks passed.
No compiler/build-server process remained before the first or after any slot.
No equality of binary bytes or exhaustive runtime equivalence is claimed.
The existing GNU-ASM-related `/lpthread` linker warning is not a new PCH flag;
the cohort does not claim a globally warning-free build.

Raw paired artifact:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49774055399/artifacts/16994253916

GitHub-provided artifact digest:
`sha256:c31338e1b37a6ccfb0d2c48dd816b581adc3ed24fbc783fd9d664dc9f3ca695d`.
No earlier VM/study timing is included in this total; no per-component
causal speedup is inferred from this two-profile comparison.

Read-only inspection of retained hosted world CL.command records confirms:

| Arm / target | Recorded commands | `/O2` | `/Od` | `/Yc` | `/Yu` |
|---|---:|---:|---:|---:|---:|
| A1/A2 world (each) | 679 | 679 | 0 | 0 | 0 |
| B1/B2 world (each) | 680 | 680 | 0 | 1 | 675 |
| Each arm, native NEON dispatch | 7 | 7 | 0 | 0 | 0 |

Representative shared settings are `/O2 /Ob2 /Oi /MD /fp:precise /std:c++17`;
candidate adds generated `/Yc` or `/Yu`, `/Fp`, and `/FI` PCH paths.
All records remain in the artifact, not just this summary. This is inspection
of already-produced hosted evidence, not a local configure/build/test or hash.

## Successful fork-native workflow

https://github.com/yeelam-gordon/opencv/actions/runs/49770108043

The actual new `.github/workflows/world-pch.yml` executed successfully at the
exact combined source head, not merely queued. It invokes the local caller with
both PCH switches and installed v143 pin, performs the full selected world build
with shared-N/server properties, then runs native `opencv_version --verbose`.
Existing upstream callers/non-Windows workflows are unchanged.

## Successful fresh combined-candidate regression

Exact regression job:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49770088866/job/153326374042

Harness `027a60063b9e0f7e5d6f1425416d60ba61666a35`, source candidate exactly as
above. Genuine hosted `windows-11-arm`, image `20261207.238.1`, native installed
v143 14.44.35207 / compiler 19.44.35230.0. All **16 check groups passed**:

- Default OFF, full combined enabled, existing master OFF, CMake disable,
  legacy skip, world OFF, STL-only, core-without-world-master.
- Real native `/Yc` and `/Yu`. Genuine C and three source compiler-setting
  categories compile without PCH.
- **120 generated-data accuracy tests: 31 core + 88 imgproc + 1 imgcodecs**,
  zero skips/errors.
- Installed CMake-package consumer: matrix product, PNG roundtrip, Gaussian
  blur, DFT roundtrip, SVD.
- ON→OFF→ON reconfigure preserves the master preference.
- x64 Ninja generated-command proof: 36 AVX2 dispatch sources without PCH,
  244 baseline PCH users, one creator, one genuine C source without PCH.
  Real compiler/SIMD probes compile/archive static libraries; no x64 linking
  or runtime claim.

Raw regression artifact:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49770088866/artifacts/16985674589

GitHub-provided artifact digest:
`sha256:9cbfe29c287f8061097296377cf7788adaac5c49eb61f556852e7b67f9124fa1`.
No local heavy hashing performed.

The overall first workflow is red because its separate paired job hit an
evidence-oracle error, not because this regression job failed. The running
regression's descriptive bound text said eight configure calls; adding STL-only
and core-without-master cases actually makes ten (eight fresh + two reconfigure).
This report corrects that metadata; executable test behavior did not change.

## Excluded failed cohort

Initial paired job:
https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49770088866/job/153326374899

Its baseline compiled successfully, exit 0, 773.0335601 seconds, but the new
oracle incorrectly searched incremental CL.command tlogs for `/MP`.
MSBuild omits that scheduling switch from those tlogs. The cache retained
`OPENCV_MSVC_PARALLEL=ON`. Failure preceded acceptance of the first observation;
there is no candidate/median/result from that cohort.
**That value is excluded from all accepted medians and percentages.**
Corrected harness `1eb2e88` retains/asserts generated multiprocess compilation
before baseline compilation and captures actual normal-verbosity compiler
commands in both arms. The complete ABBA restarts on a fresh VM.

## Reviews, credit and remaining limits

Independent bounded static risk/naming review covered the six-file diff and
surrounding mechanism, with no established source/naming defect. Medium static
confidence; it does not substitute for execution.
Official fork Copilot review at the exact head:
https://github.com/yeelam-gordon/opencv/pull/2#pullrequestreview-6368827218
One valid low finding says the old PR description's core-only timing/test
evidence does not validate the current header configuration. Accepted:
this report and fresh proof are candidate-specific; replacement PR text must
remove the stale attribution. Exact existing-PR text edits/replies require
human approval under the repository AI policy; do not falsely mark that thread
resolved before the description is corrected.

Inherited broad PR workflow `49770126709` is not a passing quality claim.
Its js/javadoc/sphinx jobs fail before compilation because
`scripts/docs-5x-source.sh` cannot fetch fork merge ref
`95551e7e842d8d45c53d3cfe013a108c6c7f923c` (`upload-pack: not our ref`).
Outstanding jobs requested OpenCV-specific custom runner labels, including
`opencv-cn-win`, `windows-arm64`, and `opencv-cn-lin-x86-64`, outside the user's
authorized genuine hosted `windows-11-arm` environment. That inherited run was
cancelled without altering any existing workflow files. Its infrastructure
owners would need fork-aware ref handling/eligible hosted runners before it
could provide broader coverage. The separate new fork-native workflow above
actually executed successfully.
Inherited readiness run `49770125466` fails because the old PR body lacks the
template checklist; the exact proposed replacement preserves it, with license
acknowledgments left for the human contributor. These limitations are not
silently treated as green checks or reasons to create an upstream PR.

Dinah Xiaoman G's Apache-2.0 five-header/native PCH work is adapted from
https://github.com/DinahK-2SO/opencv/pull/4 at `3ce6b23959c971dbb3ffff48509d198d8893bae5`
(original implementation `0496d48ca3`). Optional-core work from fork PR1 at
`a663591d419c8d8378acc69fe823cd6bd6574501` is preserved, with its branch untouched.
Dinah's https://github.com/opencv/ci-gha-workflow/pull/359 remains a separate,
unmerged cross-repository PR; this source PR carries its recipe locally,
without relying on its unmerged action. No historical percentages are summed.
Upstream opencv/opencv#31688 remains closed/unmerged; no new upstream PR.

Not a full accuracy suite or platform/toolchain matrix. STL-only was configured,
not separately runtime-built; combined STL+core is the compiled candidate.
Native runtime is ARM64 Release/shared; x64 dispatch is configure/static-probe
proof only. Unsupported compiler and old-CMake gates are not runtime-qualified.
Arbitrary contrib/source-local macro combinations are not certified. Human
code/body review remains required; no merge is authorized.

Confidence: **medium overall**. Strong exact-candidate native build, object/
symbol parity and focused accuracy evidence, but only two timed observations
per arm on one VM, a selected workload and limited platform/test scope.
Exact PR-body/comment approval and associated supersession publication remain
open; source is already fast-forwarded into fork PR2 and stays draft.
