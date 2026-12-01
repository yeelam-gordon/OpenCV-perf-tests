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
