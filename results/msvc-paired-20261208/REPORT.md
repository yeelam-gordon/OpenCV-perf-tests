# Within-VM paired MSVC confirmation — 2026-12-08

Final timing interpretation uses only the eight observations below: two independent GitHub-hosted ARM64 jobs, each running control/candidate/candidate/control sequentially on its same VM. The earlier14 valid observations are exploratory, preserved, and not pooled into these medians. Each workload has only one VM and n=2 per condition; ABBA reduces simple order drift but is not statistical proof or broad hardware validation.

Run: https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212
Executed workflow/code pin: `333eec164faeb55eaf4ba05795aec98f84413dd7`; workflow `.github/workflows/hosted-arm-storage.yml`.

## All raw observations

| Workload | Order | Condition | CPU name | CPUs | Native seconds | Configure seconds | Evidence |
|---|---:|---|---|---:|---:|---:|---|
| modular | 1 | A | Cobalt 100 | 4 | 1086.6748674 | 240.232548 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16178109022) / `01-A` |
| modular | 2 | B | Cobalt 100 | 4 | 1089.8748281 | 221.4244506 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16178109022) / `02-B` |
| modular | 3 | B | Cobalt 100 | 4 | 1101.5303507 | 221.3152088 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16178109022) / `03-B` |
| modular | 4 | A | Cobalt 100 | 4 | 1118.4883603 | 226.6376734 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16178109022) / `04-A` |
| world | 1 | world | Cobalt 100 | 4 | 590.7786554 | 208.1939988 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16175002765) / `01-world` |
| world | 2 | pch | Cobalt 100 | 4 | 403.0654394 | 185.0398044 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16175002765) / `02-pch` |
| world | 3 | pch | Cobalt 100 | 4 | 409.0948957 | 193.6311298 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16175002765) / `03-pch` |
| world | 4 | world | Cobalt 100 | 4 | 602.5723454 | 189.7012946 | [artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/48067806212/artifacts/16175002765) / `04-world` |

## Within-VM medians only

For each condition, median=(observation1+observation2)/2. Reduction%=100*(control_median-candidate_median)/control_median; positive means lower build time. Calculations use unrounded recorded seconds.

| Workload | Control n | Candidate n | Control median s | Candidate median s | Reduction |
|---|---:|---:|---:|---:|---:|
| modular | 2 | 2 | 1102.58161385 | 1095.7025894 | 0.62% |
| world | 2 | 2 | 596.6755004 | 406.08016755 | 31.94% |

### Decision from this confirmation only

- **Resource Manager: keep exact Dinah without adding RM for a claimed speedup.** Control median1102.58161385s versus RM1095.70258940s is only6.87902445s /0.62% lower. Both RM observations lie inside the control range1086.6748674–1118.4883603s; control end-to-start drift is31.8134929s. This does not demonstrate a useful incremental benefit.
- **World PCH: supported as a scoped optimization candidate.** Control median596.67550040s versus PCH406.08016755s is190.59533285s /31.94% lower. Both PCH observations are faster than both controls. This applies to the tested4.10/world recipe and host, not already-PCH-enabled modular builds or a broad no-regression guarantee.

The modular candidate adds only `/p:UseMSBuildResourceManager=true` to exact Dinah PR359 head `f41c110ae6c49fc162593c423ead99fbab97a49f`:

```text
cmake --build <fresh> --config Release --parallel N -- /p:MultiProcCL=true /p:MultiProcMaxCount=N /p:EnforceProcessCountAcrossBuilds=true /p:EnableClServerMode=true
```

N is the fixed process CPU count recorded above; no `/nr:false`. All modular cases share the same no-op TMP hook/binlog instrumentation. The world candidate changes only the external core.hpp PCH hook; the world workload is separate and never compared with modular timings.

## Pins, cache disclosure and proof

- Modular source: `db0380a7a0f76c4bd44fd1a21ebca5c1b072b402`; world4.10 source: `71d3237a093b60a27601c20e9ee6c3e52154e8b1`. Same original modular settings and all23 unchanged world prep definitions as the exploratory report.
- Every observation selected installed native ARM64 v143 `14.44.35207`, compiler `19.44.35230.0`. No tool installations, local native work, additional backend/TMP workloads, caches restored by Actions, PR creation or production-default changes.
- Separate initially absent output/temp/(world)install roots, zero prebuild project objects/PCH, new PowerShell environment per observation. Only pinned source/download caches and OS/file caches persist within each job. OS cache coldness is not claimed. Each output stays separate until VM teardown and is never copied/referenced as input to another observation; inventories and evidence, not full binaries/objects, are archived.
- Native timing excludes clone/configure, version/smoke/install/numeric verification and cleanup; PCH construction is included. The unchanged native helper stops its clock before closing its private kill-on-close Job Object and waiting for owned descendants. Every command independently records verified descendant exit; five process snapshots per VM show no MSBuild/cl/ClServer/link/PDB/tracker/VCTIP leftovers.
- 1372 actual modular project records prove the common scheduling properties and RM=true only in B. Examined 8636 non-scratch Release C/C++ command records;6477 later-observation records exactly match the2159 first-control records after normalizing fresh-output roots. MSBuild's output-path-dependent tlog-directory hash is normalized only in record keys, not compiler commands. Each build has340 C+1819 C++ records. Original default flags,2161 object/44 default-PCH/326 binary pathname inventories match.
- All four world builds preserve exactly the original1015 object paths and eight Release binary names. PCH candidates add exactly one `modules\world\opencv_world.dir\Release\cmake_pch.obj` and one PCH file; controls add none. Actual `/Yc` and `/Yu` verified; no D9002 or C4651/2/3 diagnostics.
- NEW validation: 100 completed modular smoke tests and 20 world numeric/image checks, plus version and world install. PREVIOUS exploratory validation remains separately250 smoke tests and20 world checks; counts are not presented as additional paired replications.
- Earlier cgthreads/TMP outcomes remain exploratory only: no extra full workload runs. Earlier proof retained:8636 actual C/D commands (only cgthreads differs from control),686 actual project TMP assignment/restoration records. Original failed/rejected attempts remain excluded.

## Interpretation and limitations

Final recommendations use the within-VM raw values and medians above, not the earlier mixed-family percentages. Same-VM control removes the observed CPU-family allocation confound, but OS-cache/order effects, run-to-run variability, and one VM per workload remain. No statistical significance or broad no-regression claim is made. Overall confidence: medium; execution/flags/tests/inventory evidence confidence: high; statistical strength/generalization: low (one VM and n2 per condition/workload).

Prior exploratory report and all14 raw observations: [retained report](https://github.com/yeelam-gordon/OpenCV-perf-tests/blob/2adce3d254a017ad92d1513997818bad91a0cc3f/results/msvc-incremental-20261208/REPORT.md).

Local paired evidence: `Q:\opencv-build-study\ci-msvc-20261208\paired-validation` (`REPORT.md`, `results.json`, `validation.json`, workflow/job/artifact metadata and full extracted logs/binlogs/tlogs). No failed or native-noop durations are scored. This is the single additional authorized cohort; no redispatch is planned.
