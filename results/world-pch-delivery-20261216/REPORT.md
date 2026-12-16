# Integrated OpenCV 5.x world PCH validation

AI-generated evidence summary for human review. No local builds, tests, installs,
profiling/capture, or tool installations were performed on the shared PC.

## Candidate and scope

- Baseline: OpenCV `5.x`, `96f1c178ca931d3b6880dbd9345d979c3aedc772`
  (5.2.0-dev), current upstream at delivery start.
- Integrated candidate: `446e80d9a655d31535f0b9e72343a6f3fadfe3d5`,
  [product branch](https://github.com/yeelam-gordon/opencv/tree/delivery/msvc-world-pch-20261216).
- Only opt-in `ENABLE_WORLD_PRECOMPILED_HEADERS`, OFF by default, requiring the
  master `ENABLE_PRECOMPILED_HEADERS` preference, native MSVC and CMake >=3.16.
  `OPENCV_SKIP_CMAKE_BUILTIN_PCH` and CMake's disable property remain effective.
- A PRIVATE, C++-only public core header; dispatch/per-source settings excluded.
  Legacy module PCH remains suppressed without permanently forcing the user's
  cache preference OFF. No external study hook in the product.
- No RM delivery, optimizer switches, feature/ABI configuration changes, or
  changes to Dinah PR359, HOBLPR1, old studies, or their branches.
- New patches target `5.x` under current upstream policy. A requested draft PR
  is permitted, but human review is required before marking it ready.

## Current-source same-VM ABBA

**Accepted: median1010.9676846s ->751.0312163s, a25.71% build-time saving.**
This is the observed result for this source/toolchain/cohort, not a general
speed guarantee or the historical31.94% result.

[Artifact-corrected cohort](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49691690264),
workflow `03e226e67ef5bfa10761f49c11b268cd04f60d37`.

Four fresh sequential builds on one genuine GitHub-hosted `windows-11-arm` VM:
baseline, integrated candidate, integrated candidate, baseline. Same installed
v143 `14.44.35207` / native ARM64 MSVC `19.44.35230.0`, source pins, build
parallelism, and original 23 world workload definitions. Only the candidate adds
`-DENABLE_WORLD_PRECOMPILED_HEADERS=ON`; no project-include study hook.

| Slot | Source | Build seconds |
|---|---|---:|
| A1 | baseline | 1018.9465223 |
| B1 | integrated PCH | 749.2969961 |
| B2 | integrated PCH | 752.7654365 |
| A2 | baseline | 1002.9888469 |

Runner `GitHub Actions 1000012125`, **Cobalt100 /4CPU**, image
`20261213.244.1`. Both medians use exactly these two observations per variant.

Build wall time includes PCH creation and the complete default build, not
configure/install/native checks. Initially absent build/temp/install roots; no
object/PCH/compiler cache reuse. Only source/download/OS caches persist.
Each command uses the retained kill-on-close private-job harness and verifies
owned descendants have exited. Build servers are checked between observations.

All four observations were accepted:

- **1173 original object paths**, **six binary names**, and **7529 exported
  symbol names** identical; no optimizer, feature or ABI switches changed.
- Candidate adds exactly one PCH builder object and one native MSVC PCH
  artifact, `modules/world/opencv_world.dir/Release/cmake_pch.gch`; controls
  have neither. Actual `/Yc` and `/Yu` commands retained.
- No ignored-option/invalid-PCH compiler warning; INSTALL/version/five native
  operations each succeeded; source trees unchanged.
- Five clean build-server process checks: before first and after every build;
  each logged command verified owned descendants exited.

Complete commands, inventories and binlogs:
[delivery-paired artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49691690264/artifacts/16955467354).

## Correctness evidence at the exact integrated candidate

[Full regression acceptance run](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49693312687),
job `153072266706`, workflow
`eb83e4a4f683b4f39af3a1b078eb6b31a079d0cd`, **succeeded**:

- All 13 native ARM64 check groups and the x64 generated-dispatch group passed
  together after the independently proven harness corrections.
- Default OFF, explicit ON, master OFF, CMake disable, skip-builtin, world OFF.
- Same-directory ON -> OFF -> ON reconfigure without reasserting master
  preference; master cache stayed ON.
- Expanded correctness workload builds world plus core/imgproc/imgcodecs tests.
  This is separate from the unchanged performance workload.
- Actual native `/Yc` and `/Yu`; genuine C source and all three per-source
  COMPILE_FLAGS/COMPILE_OPTIONS/COMPILE_DEFINITIONS categories compile without
  PCH. Test-only fixtures are external to the product.
- **120 native accuracy tests**: 31 core, 88 imgproc, 1 imgcodecs; zero skips or
  failures, exact mandatory cases and family minima, empty external-data path.
  Covers arithmetic/reductions/DFT, filtering/smoothing/color/resize and PNG.
- Installed CMake-package consumer passed matrix product, PNG roundtrip,
  Gaussian blur, DFT roundtrip and SVD. No build-tree DLL fallback.
- These ARM64 checks also passed in preceding runs49683373655/49688283059;
  their later optional cross-toolchain infrastructure failures are retained
  below, not misreported as whole-run successes.

[Focused dispatch follow-up](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49692808710),
job `153070523852`, workflow
`eb83e4a4f683b4f39af3a1b078eb6b31a079d0cd`, **succeeded**:

- Already-installed Ninja and native ARM-hosted x64 MSVC 19.44, no installation.
- Real static-library compiler/SIMD probes (compile/archive, not forced IDs).
- Generated commands: **36 AVX2 dispatch sources without PCH**, **244 baseline
  world PCH users**, **one PCH creator**, **one C source without PCH**.
- No x64 workload linking, execution or runtime claim. ARM64 tests were
  explicitly not rerun/imported by this focused job.
- The final full regression acceptance run above repeated both the native
  checks and this dispatch proof successfully in one green cohort.

## Harness dispositions and retained failures

No product changes or performance-flag changes were made to repair these:

1. New unregistered workflow filename dispatch returned404 without creating a
   run. Use the already-registered workflow on the new experiment branch.
2. [49682060527](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49682060527):
   successful default-OFF configure; strict-mode projection on an empty
   dispatch list failed reporting. Corrected empty-list serialization.
3. [49680578860](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49680578860):
   baseline build/INSTALL/version passed; old import-library filename selector
   failed. Current5.x GNU ASM initialization yields native-MSVC
   `libopencv_world520.dll` / `libopencv_world520.dll.a`; discover actual names.
4. [49683373655](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49683373655):
   native regression checks passed; optional x64 VS configure failedMSB8020
   because installed compiler binaries lacked v143 x64 MSBuild targets. The
   paired baseline built/installed, but its old4.10 consumer used the `Mat_ <<`
   initializer removed in5.x. Reused the separately proven OpenCV5 consumer.
5. [49687259479](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49687259479):
   baseline accepted and full integrated candidate build succeeded; a `.pch`-
   only inventory selector failed. Retained native MSVC binlog explicitly shows
   `/Fp .../cmake_pch.gch`: GNU ASM initialization also changes the PCH suffix.
   Count the actual artifact; do not change the workload to normalize names.
6. [49688283059](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/49688283059):
   all native ARM64 checks passed again. Optional x64 Ninja compiler check
   compiled but Debug linking lacked `MSVCRTD.lib`. The focused follow-up uses
   genuine compile/archive probes and explicitly makes no x64 linking claim.

Failed/partial cohorts are not pooled into the accepted ABBA statistic, and no
timings are compared across Cobalt100/Cobalt200 VM families. Upstream's existing
GNU-ASM-related `/lpthread` linker warning is not a PCH validity warning and was
not "fixed" by changing the requested workload.

## Historical study and limits

[Original OpenCV4.10 study](https://github.com/yeelam-gordon/OpenCV-perf-tests/blob/fabf69f7c3ab5939f44905dd903d431817e54e4b/results/msvc-paired-20261208/REPORT.md):
31.94% saving on its own pinned OpenCV4.10/Cobalt100 cohort, including creation.
That number is not a claim about this newer source or a cross-VM comparison.

This is not broad NoReg, a full test suite, or a full compiler/platform matrix.
Runtime proof is Release/shared native ARM64 MSVC19.44 on hosted Windows11.
x64/Ninja evidence is generated-command proof only; older CMake and unsupported
compiler gates are structurally guarded but not exercised with installed older
tools. The new feature remains OFF by default. Human content review is required
for ready-for-review publication; no merge is authorized.
