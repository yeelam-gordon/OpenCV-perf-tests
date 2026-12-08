# Bounded hosted incremental MSVC study

## Authorized within-VM confirmation

The original 14 accepted observations are exploratory because independent
hosted VMs mixed CPU families. The follow-up workflow executes exactly two
parallel hosted jobs: modular A/B/B/A (B adds Resource Manager), and separate
world/pch/pch/world. No backend-thread or project-TMP workload reruns.
Each observation uses a separate PowerShell process and brand-new output,
temporary and install directories. Only pinned source/download caches and
OS/file caches are shared inside a job; objects and PCH files are never reused.
The first control gates the remaining three observations. Owned command
descendants are verified exited after private-job cleanup outside timing, and
compiler/MSBuild/ClServer processes must be absent between observations.
Final recommendations use each job's within-VM medians only, never cross-family
pooling. This is still only one VM and two observations per condition/workload.

The immutable control is PR359 head `f41c110ae6c49fc162593c423ead99fbab97a49f`:
`cmake --build <fresh> --config Release --parallel N -- /p:MultiProcCL=true /p:MultiProcMaxCount=N /p:EnforceProcessCountAcrossBuilds=true /p:EnableClServerMode=true`,
where N is process-visible logical CPU count, with configured parallel fallback.
No `/nr:false`, analysis resolver, compiler cache, source changes, or installations.

Cases: A control, B adds only `UseMSBuildResourceManager=true`, C/D add only
`/cgthreads1` or `/cgthreads2` to both C and C++ flags, E adds only per-project TMP.
All cases import the same hook and record the same execution-time properties;
the TMP portion is a no-op except E. A native binary log is enabled identically.
The TMP target uses `SetEnv` before `BeforeClCompile`, a directory under
`IntDirFullPath`, and restores TMP before `AfterClCompile`.

Two fresh observations per case. A1 must pass preflight, full build and
18 core + 7 imgproc smoke tests before the other nine separate hosted VMs start.
Matrix fail-fast prevents prolonged execution after a newly detected failure.
Each modular VM validates actual C/C++ cgthreads switches and no D9002, and actual TMP
set/restore execution in tiny remote fixtures before its workload.

Only standard GitHub-hosted `windows-11-arm` is permitted. Installed native
ARM64 v143 14.44.35207 / compiler19.44 is mandatory; inventory is retained,
and absence fails before full work. Known-broken19.52 is never selected.
Full unchanged OpenCV pin remains `db0380a7a0f76c4bd44fd1a21ebca5c1b072b402`;
flags remain `/Z7`, examples ON, nonfree ON, Release, OpenCL OFF.

Native time excludes configure, fixture/preflight, smoke, and evidence extraction.
The retained accepted study's owned-job helper is reused unchanged; process/node
reuse and cleanup lifecycle are identical across cases, outside measured clocks.
Compiler tlogs, binary logs, executed property records, inventories, smoke XML,
source cleanliness, exact commands, resources, and environment are retained.
Failed or native-noop observations are never scored. Separate VMs introduce
between-machine noise; two observations cannot establish statistical significance.
The proof collector deliberately excludes compiler-ID, CMakeScratch/TryCompile
and non-Release tlogs. Remote regression fixtures require real C and C++ options,
exclude unflagged scratch/Debug records, and reject a missing real C++ option.
This fixes the demonstrated preflight-only proof-scope defect; failed attempts
are retained and never scored.

Backend options append through ClCompile AdditionalOptions, never by replacing
CMAKE_C_FLAGS/CXX_FLAGS. The immutable accepted A cache supplies a four-property
default-flags guard; accepted backend commands must equal A after removing only
the requested cgthreads option. Original override-based C/D observations are
retained but explicitly rejected by the study dispositions.

The separate HOBL4.10 world submatrix uses source
`71d3237a093b60a27601c20e9ee6c3e52154e8b1` and all23 unchanged definitions in
`world-plan.json`, two observations per baseline/PCH case. Its own baseline
gates the other three world observations independently from the modular gate.
The PCH-only hook, install,8-binary/original1015-object-path parity plus one
PCH object, valid PCH create/use and five native numeric/image checks are required.
No world timings are pooled with modular results.

The VS generator names its PCH output `cmake_pch.obj`/`cmake_pch.pch`, rather
than the Ninja-style `cmake_pch.cxx.obj`. Accept exactly one generator-native PCH
object only when all original1015 object paths remain identical.
An immutable accepted baseline artifact gates scoped resumes; completed accepted
observations are not repeated when a deterministic proof-only defect is fixed.

The hosted label was observed to mix Cobalt100 and Cobalt200. Raw mixed-family
median differences are not causal flag effects. Retain each CPU label and show
same-family descriptive comparisons, with their smaller sample counts.
Read-only binlog replay is a separate metadata job; it performs no native build.

No local native command is run by publication or monitoring.
