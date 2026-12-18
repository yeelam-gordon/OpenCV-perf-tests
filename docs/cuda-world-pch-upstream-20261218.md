# Windows x64 CUDA world PCH: upstream 5.x refresh

**PASS — high confidence for the tested build, install, and link configurations.** This refresh complements the [original fork PR2 verification](https://github.com/yeelam-gordon/OpenCV-perf-tests/blob/3ad056172729652b4fe0654c571aa1d117dca037/docs/cuda-world-pch-validation-20261218.md); it does not replace or alter that evidence.

| Input | Exact revision |
|---|---|
| Upstream OpenCV `5.x` base | [`7c255ac05dcf30a2ede420326bf67a0710614802`](https://github.com/opencv/opencv/commit/7c255ac05dcf30a2ede420326bf67a0710614802) |
| Fork candidate | [`1ff4ef0e3a9e427fd425282ec13dffd410ce4c3b`](https://github.com/yeelam-gordon/opencv/commit/1ff4ef0e3a9e427fd425282ec13dffd410ce4c3b) |
| `opencv_contrib` `5.x` | [`0a2b6ca6e8a1f8a40a6a6af0387635bb8e03c4e5`](https://github.com/opencv/opencv_contrib/commit/0a2b6ca6e8a1f8a40a6a6af0387635bb8e03c4e5) |
| Benchmark harness | [`ee7a01e98e802ba8bf5afae9fe365f316d31faad`](https://github.com/yeelam-gordon/OpenCV-perf-tests/tree/ee7a01e98e802ba8bf5afae9fe365f316d31faad) |

The candidate is the direct child of the listed upstream base and has the same three-file net patch and resulting file blobs as fork PR2. `opencv/opencv:5.x` still pointed to the tested base when the results were closed. No PR or benchmark default branch was edited.

## Hosted evidence

[Run 50320079273](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273) used GitHub-hosted `windows-2022` x64, image `20261213.394.1`, CMake 3.31.6, native x64 MSVC 19.44.35230, and NVIDIA CUDA 12.9 Update 1 (NVCC 12.9.86), targeting SM 86 only. Each arm used fresh source, build, and install directories. Both detection paths used the same compiler, package hashes, and module selection (`core`, `imgproc`, `cudev`, `cudaarithm`, `cudaimgproc`, `world`, and required dependencies). Generic ASM autodetection was disabled to avoid the hosted MinGW assembler contaminating MSVC linker flags. No PCH option was passed.

| CUDA path | Revision | Hosted job | Raw artifact | Artifact SHA-256 |
|---|---|---|---|---|
| Legacy FindCUDA | Base | [PASS](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/job/155220330961) | [ZIP](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/artifacts/17239485794) | `7350528724acec916db6bc17e5d307ec8958bec523e2f7b3f44676f6ea163e6a` |
| Legacy FindCUDA | Candidate | [PASS](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/job/155220330866) | [ZIP](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/artifacts/17239125998) | `fd1cc6364cbe6b6aea2d535188da34d35b388511a4228ad2c8ec2a5b50622080` |
| First-class CUDA | Base | [PASS](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/job/155220330260) | [ZIP](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/artifacts/17238173125) | `598bb88e98b0d03fe1c669645dcadc1728ce03287507a06a2e9282dbaa732634` |
| First-class CUDA | Candidate | [PASS](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/job/155220330847) | [ZIP](https://github.com/yeelam-gordon/OpenCV-perf-tests/actions/runs/50320079273/artifacts/17237397312) | `8563590aa205c9f646a88a676f53f6502192078c1e022e01659f4849c6a752af` |

All four configured `WITH_CUDA=ON` and produced `HAVE_CUDA`, actual NVCC compilations, a CUDA `gpu_mat` object, and an installed shared `opencv_world520.dll` exporting `cv::cuda::GpuMat::defaultAllocator()` and `cv::cuda::cvtColor`. The independent installed-package C++ consumers linked, and `dumpbin /imports` verified both symbols in each executable. The candidate created a 64,880,640-byte MSVC PCH in each lane (one `/Yc` and 240 `/Yu` C++ entries); the base and NVCC compilations had no PCH. Within each lane, 186 selected cache settings matched; 242 common C++ entries matched after excluding only PCH options and normalizing arm paths; logged NVCC commands matched after normalizing arm paths and MSBuild task IDs (53 legacy, 106 first-class lines).

Raw logs and exact invocations are retained in the artifact ZIPs (`commands.txt`, `toolchain.txt`, project/cache and build evidence, NVCC commands, CL tlogs, and binary imports/exports), with local copies under `local-evidence\50320079273` in the isolated benchmark worktree. This is build/install/link evidence, not a timing, GPU-execution, or kernel-correctness result.
