# Windows x64 CUDA `opencv_world` PCH verification — 2026-12-18

This is a compatibility check for [fork PR 2](https://github.com/yeelam-gordon/opencv/pull/2), not a timing study. No OpenCV source, PR, benchmark default branch, shared runner, or local build was changed.

| Input | Exact revision |
|---|---|
| Unpatched fork base | `96f1c178ca931d3b6880dbd9345d979c3aedc772` |
| Fork PR head | `57038b7f0dcce97da2b8199ae33e16ad49e4ac58` |
| `opencv_contrib` 5.x as of the base's commit time | `0a2b6ca6e8a1f8a40a6a6af0387635bb8e03c4e5` |

The [branch-local harness](../ci/cuda-world-pch/Compare.ps1) uses the existing hosted workflow registration, GitHub-hosted `windows-2022`, VS 2022 native x64, and Release shared libraries. It obtains CUDA Toolkit 12.9 Update 1 from NVIDIA's [redistributable manifest](https://developer.download.nvidia.com/compute/cuda/redist/redistrib_12.9.1.json) when not already installed; the script pins individual package SHA-256 values. No NVIDIA driver, GPU access, or kernel execution is required or claimed.

Both arms in a lane use fresh source/build/install directories and the same options: `WITH_CUDA=ON`, SM 86 only, `BUILD_opencv_world=ON`, and `BUILD_LIST=core,imgproc,cudev,cudaarithm,cudaimgproc,world`. AOT CUDA HAL is included; cuBLAS, cuFFT, cuDNN, CUDA video codecs, apps, language bindings, and OpenCV's own test suites are outside this scope. No PCH option is passed. The independent installed CMake consumer references both `cv::cuda::GpuMat::defaultAllocator()` and `cv::cuda::cvtColor`; its executable import table is checked against the installed world DLL's exports. The executable is not run.

## What the two lanes exercise

- **Legacy FindCUDA**: `ocv_add_library` runs `ocv_cuda_compile` / `CUDA_COMPILE` and adds the resulting CUDA objects to the world library. The candidate applies its PCH only to the world's C++ compilation after target creation; the CUDA custom commands remain separate.
- **First-class CUDA**: `ocv_add_library` passes `.cu` sources through to CMake as CUDA-language sources. The candidate's `COMPILE_LANGUAGE:CXX` PCH entries are intended to leave the CUDA compile rules unaffected. The experiment checks actual commands, not only this source-level intent.
- Both routes must have actual `HAVE_CUDA`, `.cu` compilation, and a CUDA `gpu_mat` object alongside the C++ world build. This matters because the non-CUDA core has a stub allocator, so a link alone is not evidence that the original CUDA world risk was exercised. The historical Windows CUDA-world allocator link report was [#4936](https://github.com/opencv/opencv/issues/4936); [#5969](https://github.com/opencv/opencv/pull/5969) and [#5979](https://github.com/opencv/opencv/pull/5979) explain the old CUDA object-routing and PCH changes.

## Runs and raw evidence

- [Initial hosted dispatch](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50307268852): the initial [legacy job](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50307268852/job/155176169394) stopped at a harness quoting issue on both revisions. CMake's `FindCUDA` macro reparsed an untyped Windows toolkit path and rejected `\a`; [raw artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50307268852/artifacts/17229454991), SHA-256 `ab1e7c629c97fb0b32a56116870f4bdfcd8b37d0afa9c0338c816da68745bcc2`. This was not an OpenCV link result.
- The [initial first-class job](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50307268852/job/155176168744) compiled and linked the world DLL on **both** revisions. It stopped before the consumers because the harness expected `opencv_world*.dll` and `cmake_pch*.pch`, whereas these generated projects use `libopencv_world520.dll` and `cmake_pch.gch`. [Raw artifact](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50307268852/artifacts/17232384554), SHA-256 `e5b8cf7d1656ea9c0463b91a4e593098f1d00e516f0492ec175887e2c2a589f2`.
  - Both arms report `HAVE_CUDA`, all requested modules, 106 distinct logged NVCC compile lines (identical after normalizing arm paths and MSBuild diagnostic task IDs), and a roughly 9.7 MB CUDA `gpu_mat.obj`. There are no PCH options on the NVCC compilations. The baseline C++ tlogs have no `/Yc` or `/Yu`; the PR head tlogs have one `/Yc` and 241 `/Yu` entries. The 243 common C++ entries match once arm paths and PCH options are removed; the 185 selected build, feature, C++ flag, and architecture cache entries are equal.
- [First-class consumer-link retry](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50312561151) accepts the actual output filenames and checks the installed consumer before asserting on the captured compile evidence.
- [Legacy retry with typed CMake cache paths](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50307961384) uses the same source revisions and settings.
