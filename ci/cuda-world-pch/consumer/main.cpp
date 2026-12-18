#include <cstdio>
#include <opencv2/core/cuda.hpp>
#include <opencv2/cudaimgproc.hpp>

namespace {
auto* volatile convert = &cv::cuda::cvtColor;
}

int main()
{
    auto* allocator = cv::cuda::GpuMat::defaultAllocator();
    std::printf("allocator: %p\n", static_cast<void*>(allocator));
    // Keep an import of the CUDA module export without invoking a GPU operation.
    return allocator && convert ? 0 : 1;
}
