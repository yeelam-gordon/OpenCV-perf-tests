> **Exploratory original matrix.** The14 observations below remain valid native evidence but are not the final performance recommendation. See the [subsequent within-VM ABBA confirmation](https://github.com/yeelam-gordon/OpenCV-perf-tests/blob/experiment/msvc-incremental-20261208/results/msvc-paired-20261208/REPORT.md); no cross-family pooling is used there.

# Executed hosted MSVC optimization study — 2026-12-08

## Outcome and direct answer

**14 accepted observations: two per case; no failed, cancelled, no-op, or experimentally invalid duration is scored.**

**Does Resource Manager add benefit on top of Dinah PR359?** It was tested against
the exact recommended profile, not CI-default8 or HOBL+nrfalse. On the recorded
Cobalt100 hardware family, its one observation was **4.28% faster**
than the median of two A controls. That is suggestive, not conclusive.
The raw 19.82% mixed-VM median difference is **not attributable to the flag**:
B included a Cobalt200 VM, whereas both A controls were Cobalt100.

The Cobalt100-only world comparison is **34.41% lower native build time with PCH**, using two PCH observations against only 1 same-family control observation. This is promising descriptive evidence, not a significance claim.

**Confidence: high in execution/flags/tests/inventory evidence; low statistical
strength for performance effects.** There are only two observations per case,
unequal CPU-family distributions, mostly one matched treatment/control, and no
randomized same-VM pairing. No statistical significance or broad NoReg is claimed.

## Current OpenCV modular matrix

Seconds. A is exact Dinah; B=A+Resource Manager; C=A+cgthreads1;
D=A+cgthreads2; E=A+per-project TMP. Raw medians are descriptive, not CPU-adjusted.
Configure is separate from the native build clock.

| Case | Accepted | CPU families in observation order | Native build observations s | Raw median build s | Raw median reduction (hardware-confounded) | Median configure s |
|---|---:|---|---|---:|---:|---:|
| A | 2 | Cobalt 100 / Cobalt 100 | 1119.459 / 1062.012 | 1090.735 | 0.00% | 226.433 |
| B | 2 | Cobalt 200 / Cobalt 100 | 704.914 / 1044.087 | 874.500 | 19.82% | 189.583 |
| C | 2 | Cobalt 100 / Cobalt 100 | 1144.919 / 1040.464 | 1092.691 | -0.18% | 228.899 |
| D | 2 | Cobalt 100 / Cobalt 100 | 1058.694 / 1092.478 | 1075.586 | 1.39% | 226.341 |
| E | 2 | Cobalt 100 / Cobalt 200 | 1002.221 / 689.302 | 845.762 | 22.46% | 187.528 |

The original C/D observations were rejected during the strict evidence audit:
setting CMAKE_C_FLAGS/CXX_FLAGS replaced MSVC defaults. Their logs remain intact,
their times are excluded by `dispositions.json`, and only corrected C/D were
rerun. Accepted C/D instead append the option through imported ClCompile metadata.
Their CMake C/CXX and Release flags equal A; **all 8,636 actual C/D workload
commands equal A after removing only the one tested cgthreads option**.

## Separate HOBL4.10 world/PCH matrix

These are a different source/workload, never pooled with the modular experiment.
All 23 original prep definitions remain unchanged. Both world cases use the same
CPU-sized Dinah scheduling profile, stable installed compiler, native lifecycle,
install and numeric verifier; only the external world PCH hook differs.
This does not measure the separate local HOBL PR1+nrfalse profile.

| Case | Accepted | CPU families in observation order | Native build observations s | Raw median build s | Raw median reduction (hardware-confounded) | Median configure s |
|---|---:|---|---|---:|---:|---:|
| world | 2 | unknown / Cobalt 100 | 388.516 / 667.364 | 527.940 | 0.00% | 183.286 |
| pch | 2 | Cobalt 100 / Cobalt 100 | 441.323 / 434.174 | 437.748 | 17.08% | 222.116 |

The first accepted world control did not retain a direct CPU-family name.
Read-only hosted replay of its binlog and calibrated A/B binlogs found no
retained CPU environment/project identifiers; its family stays **unknown**.
It is not guessed from its faster time. Subsequent world/PCH cases directly
record Win32_Processor.Name. Raw world medians therefore are not causal effects.

### Hardware-family-matched descriptive comparisons

References are A within the modular workload, and world within the world workload.
“Unavailable” means no same-family control; it is not zero benefit.

| CPU family | Case | n | Baseline n | Median native s | Descriptive reduction vs same-family baseline |
|---|---|---:|---:|---:|---:|
| Cobalt 100 | A | 2 | 2 | 1090.735 | 0.00% |
| Cobalt 100 | B | 1 | 2 | 1044.087 | 4.28% |
| Cobalt 100 | C | 2 | 2 | 1092.691 | -0.18% |
| Cobalt 100 | D | 2 | 2 | 1075.586 | 1.39% |
| Cobalt 100 | E | 1 | 2 | 1002.221 | 8.12% |
| Cobalt 100 | world | 1 | 1 | 667.364 | 0.00% |
| Cobalt 100 | pch | 2 | 1 | 437.748 | 34.41% |
| Cobalt 200 | B | 1 | 0 | 704.914 | unavailable |
| Cobalt 200 | E | 1 | 0 | 689.302 | unavailable |
| unknown | world | 1 | 1 | 388.516 | unavailable |

## Accepted proof, not merely configured properties

- Every native and configure process exited 0 without timeout. All output
  directories were previously absent; there were zero prebuild project
  objects/PCH. Configure compiler-ID/scratch outputs are recorded separately.
  No restored object/PCH/compiler caches. File/page-cache coldness is not claimed.
- All ten modular inventories contain 2,161 objects, 44 default PCH files and 326
  exe/dll files (including configure probes). All output pathname sets match.
  Actual Release compile proof contains 340 C and 1,819 C++ records per build.
- All four world cases preserve the exact original 1,015 workload object paths
  and original eight Release binary names. PCH cases add exactly one PCH object
  and one PCH file; controls add neither. Native clocks include PCH construction.
  The VS generator emits `cmake_pch.obj`/`cmake_pch.pch`, not the Ninja-style
  `cmake_pch.cxx.obj`; this generator-specific filename adaptation is explicit.
  Actual `/Yc` and `/Yu` commands are retained. The parent-provided core.hpp recipe
  was unchanged; no header correction was needed.
- Actual native logs contain no D9002 ignored-option or C4651/2/3 invalid-PCH
  diagnostics. Both cgthreads options also pass actual C and C++ tiny-fixture
  command checks on each relevant hosted VM.
- 3,430 execution-time project property records verify the common Dinah budget
  and server settings. All 343 records per B observation contain
  `UseMSBuildResourceManager=true`; A and the other cases leave it unset.
  This proves setting application, not statistical attribution of timing.
- TMP treatment applies to 343 compiling projects per E observation.
  All 686 actual proof records match the IntDirFullPath-based TMP assignment and
  restoration to the original TMP. `SetEnv` runs before `BeforeClCompile` and
  restoration before `AfterClCompile`, imported through
  `ForceImportBeforeCppTargets`. Other cases import the same no-TMP behavior.
- All ten modular builds pass version plus 18 core and 7 imgproc completed,
  non-skipped XML tests: **250 passing tests**. All four world builds pass
  install, installed version and five native numeric/image checks:
  matrix product, PNG roundtrip, Gaussian blur, DFT roundtrip, SVD (**20 checks**).
- Source trees remain clean. Toolchain paths, 23 world flags, caches, actual
  commands, inventories, property/TMP records and tests are independently
  checked by `validation.json`. Inventory parity means path/workload parity,
  not byte-identical binaries.

## Exact baseline and pins

- Full current PR359 metadata and diff were retrieved before publication:
  https://github.com/opencv/ci-gha-workflow/pull/359
  head `f41c110ae6c49fc162593c423ead99fbab97a49f`,
  base `376be21f81803debb7db11a370d7f1bc7ef95792`.
  Retained as `PR359.json` and `PR359.diff`.
- Modular OpenCV pin was deliberately retained:
  `db0380a7a0f76c4bd44fd1a21ebca5c1b072b402`, no contrib or source edits.
- World OpenCV4.10 pin:
  `71d3237a093b60a27601c20e9ee6c3e52154e8b1`.
- Genuine isolated GitHub-hosted `windows-11-arm` VMs, ARM64, four visible CPUs,
  approximately 16GiB RAM, image `20261127.230.1`; pool mixed Cobalt100/200.
- Every case explicitly selected existing native ARM64 v143
  `14.44.35207`, compiler `19.44.35230.0`; actual CMake-selected compiler paths
  match inventory. VS Enterprise 18.12.12412.261, MSBuild 18.12.3, CMake 4.5.1.
  No installations, no self-hosted/x64 fallback, no known-broken19.52 replay.

Current modular configuration:

```powershell
cmake -S $source -B $fresh -G "Visual Studio 18 2026" -A ARM64 `
  -T v143,version=14.44.35207 `
  "-DCMAKE_GENERATOR_INSTANCE=C:\Program Files\Microsoft Visual Studio\18\Enterprise" `
  -DCL_Z_OPTION=/Z7 -DBUILD_EXAMPLES=ON -DOPENCV_ENABLE_NONFREE=ON `
  -DCMAKE_BUILD_TYPE=Release -DWITH_OPENCL=OFF
```

Tests, perf and examples are not disabled/reduced for the modular workload.
Installed optional dependencies are those of the pinned hosted image, not a
claim of identical production Python/dependency provisioning.

Exact native A production arguments:

```powershell
cmake --build $fresh --config Release --parallel 4 -- `
  /p:MultiProcCL=true /p:MultiProcMaxCount=4 `
  /p:EnforceProcessCountAcrossBuilds=true /p:EnableClServerMode=true
```

N is `[Environment]::ProcessorCount`, with the configured parallel fallback;
all accepted VMs exposed 4. `CMAKE_BUILD_PARALLEL_LEVEL=8` is merely the configured
fallback, not the actual project/compiler limit. No `/nr:false`.
All modular cases add the same hook import and native binlog instrumentation.
B adds only `/p:UseMSBuildResourceManager=true`; C/D add only
`/p:StudyBackendThreads=1/2`, which appends compiler `/cgthreads1/2` without
replacing defaults; E adds only `/p:StudyProjectTemp=true`.
Exact expanded commands are in every artifact's `*.command.txt`, evaluated
compiler commands/tlogs, and `native.binlog`.

All 23 unchanged world prep definitions:

```text
-DCMAKE_BUILD_TYPE=Release
-DBUILD_opencv_world=ON
-DWITH_ITT=OFF
-DWITH_OPENCL=OFF
-DWITH_OPENCLAMDBLAS=OFF
-DWITH_OPENCLAMDFFT=OFF
-DWITH_OPENCL_D3D11_NV=OFF
-DWITH_DIRECTML=OFF
-DWITH_DIRECTX=OFF
-DWITH_ADE=OFF
-DWITH_CAROTENE=OFF
-DBUILD_opencv_python2=OFF
-DBUILD_opencv_python3=OFF
-DWITH_PYTHON=OFF
-DBUILD_opencv_python_bindings_generator=OFF
-DBUILD_opencv_python_tests=OFF
-DOPENCV_SKIP_PYTHON_LOADER=ON
-DOPENCV_PYTHON_SKIP_DETECTION=ON
-DBUILD_PERF_TESTS=OFF
-DBUILD_TESTS=OFF
-DPYTHON_EXECUTABLE=
-DPYTHON3_EXECUTABLE=
-DPYTHON2_EXECUTABLE=
```

World uses the same installed generator/architecture/toolset adaptation above.
PCH adds only
`-DCMAKE_PROJECT_opencv_world_INCLUDE=<owned-study>\WorldPchStudy.cmake`.
The hook defers target_precompile_headers on opencv_world only with core.hpp;
it bypasses world's forced-OFF integration without changing source.

## Clocks, isolation, ownership and execution

Native time excludes configure, source/download checkout, tiny preflight,
verification/install, artifact extraction and process cleanup. No advisor
resolver ran before any build (or at all). Read-only CPU replay happened on
hosted VMs, outside native clocks. The retained accepted harness's private
owned-job helper is unchanged and cleans command descendants outside clocks;
node/process-reuse lifecycle is identical across compared cases.

The first full accepted A baseline gated the remaining modular observations;
jobs then ran concurrently on separate VMs. The separate world baseline gated
its own cases. Scoped resumes verified the immutable accepted baseline artifact
and ran only missing/rejected observations, never repeating accepted cases.
No object/PCH artifacts from a baseline were supplied to any compilation.

No local native build/configure/install/test/capture or hash-heavy work ran.
The shared-PC lock/allowlist was not modified. No PR was created, no production
default branch was changed, and old study evidence was not modified.

## Workflow/run/artifact provenance

Owned experiment branch:
https://github.com/yeelam-gordon/OpenCV-perf-tests/tree/experiment/msvc-incremental-20261208

Executed implementation pins:

- A/B/E: `719a39391825048843453810d4d7dae6513a757e`.
- Corrected C/D: `15de348cd0612c8ce2201e4bd8ff12f2f27882a8`.
- Accepted world1: `44a8b0136d8c63d1f82e501e2f58acb99c17335b`.
- Accepted PCH1/2: `2f2a31193dcef7066010a333f24e56848a019fd1`.
- Accepted world2: `d5b45c100ef06d83395d1122be908ab6b2c48e51`.

For each exact SHA, workflow path is
`.github/workflows/hosted-arm-storage.yml`, scripts are `ci/msvc-study`.
The existing registered workflow filename is reused only on this owned branch.

| Accepted observation | Immutable run | Evidence artifact |
|---|---|---|
| msvc-A-1 | [48046388121](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121) | [artifact 16162908507](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121/artifacts/16162908507) |
| msvc-A-2 | [48046388121](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121) | [artifact 16164253770](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121/artifacts/16164253770) |
| msvc-B-1 | [48046388121](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121) | [artifact 16163582634](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121/artifacts/16163582634) |
| msvc-B-2 | [48046388121](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121) | [artifact 16165500255](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121/artifacts/16165500255) |
| msvc-E-1 | [48046388121](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121) | [artifact 16163538597](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121/artifacts/16163538597) |
| msvc-E-2 | [48046388121](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121) | [artifact 16164356020](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48046388121/artifacts/16164356020) |
| msvc-C-1 | [48061492771](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771) | [artifact 16169027687](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771/artifacts/16169027687) |
| msvc-C-2 | [48061492771](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771) | [artifact 16169732940](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771/artifacts/16169732940) |
| msvc-D-1 | [48061492771](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771) | [artifact 16168853350](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771/artifacts/16168853350) |
| msvc-D-2 | [48061492771](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771) | [artifact 16169832951](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48061492771/artifacts/16169832951) |
| world-world-1 | [48052233177](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48052233177) | [artifact 16165366094](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48052233177/artifacts/16165366094) |
| world-pch-1 | [48055544738](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48055544738) | [artifact 16164624123](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48055544738/artifacts/16164624123) |
| world-pch-2 | [48055544738](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48055544738) | [artifact 16167000675](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48055544738/artifacts/16167000675) |
| world-world-2 | [48058377539](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48058377539) | [artifact 16166738995](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48058377539/artifacts/16166738995) |

Some aggregate runs conclude failure because an unrelated world proof guard
failed after successful modular/PCH jobs. Only individually accepted,
independently verified observations in the table are scored; `runs.json`
retains actual aggregate conclusions rather than relabelling runs as success.

## Preserved rejections and bounded repairs

- Initial preflight failures: bare executable lookup; compiler-ID tlog incorrectly
  required to carry workload flags; multiple Git application paths accidentally
  joined. Fixed before full native work, with known-scratch and positive/negative
  workload regression fixtures retained.
- World proof corrections: exclude configure probes/Debug/3rdparty DLL copies
  from original workload counts; run verifier command through a correctly
  quoted owned PowerShell/batch adapter; recognize the VS PCH object name; handle
  an empty PCH file set in the control. Existing accepted observations were reused.
- The original four C/D native/smoke successes are experimentally rejected for
  replaced MSVC defaults; `dispositions.json` is explicit and preserves originals.
  Additive-metadata reruns preserve default flags and actual command equivalence.
- CPU replay required resolving existing engine dependencies and using installed
  Windows PowerShell/.NET Framework. It performed no native build; empty retained
  CPU fields were not turned into invented hardware labels.

All failed/cancelled/rejected logs, command results, binlogs and archives remain
under their original attempt directories. Their durations are never pooled.
Run accounting: nine native/gating workflow attempts including repairs/resumes,
and five read-only metadata replay attempts; not nine repetitions of the cohort.
All owned runs are terminal and bounded monitors have exited; no background
benchmark job remains. No further dispatch is planned.

Persistent local evidence:
`Q:\opencv-build-study\ci-msvc-20261208`, including `results.json`,
`validation.json`, `dispositions.json`, accepted/raw and CPU-family tables,
`runs.json`, workflow publications, job/run metadata, artifacts and Actions logs.
