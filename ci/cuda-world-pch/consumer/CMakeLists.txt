cmake_minimum_required(VERSION 3.18)
project(installed_cuda_world_consumer LANGUAGES CXX)
find_package(OpenCV CONFIG REQUIRED COMPONENTS core cudaarithm cudaimgproc
             PATHS "${WORLD_INSTALL}" NO_DEFAULT_PATH)
add_executable(cuda_world_consumer main.cpp)
target_link_libraries(cuda_world_consumer PRIVATE ${OpenCV_LIBS})
