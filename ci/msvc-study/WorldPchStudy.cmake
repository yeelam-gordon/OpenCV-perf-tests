function(study_enable_world_pch)
  if(NOT TARGET opencv_world)
    message(FATAL_ERROR "World PCH study requires the opencv_world target")
  endif()
  target_precompile_headers(opencv_world PRIVATE
    "$<$<COMPILE_LANGUAGE:CXX>:${OpenCV_SOURCE_DIR}/modules/core/include/opencv2/core.hpp>")
endfunction()

cmake_language(DEFER CALL study_enable_world_pch)
