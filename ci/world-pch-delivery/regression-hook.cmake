# Inject only from the regression runner; the product needs no test hook.
if(PROJECT_NAME STREQUAL "opencv_world")
  set_property(GLOBAL PROPERTY WORLD_PCH_REGRESSION_FIXTURE_DIR "${CMAKE_CURRENT_LIST_DIR}")
  cmake_language(DEFER CALL world_pch_regression_finish)
  function(world_pch_regression_finish)
    get_property(fixture_dir GLOBAL PROPERTY WORLD_PCH_REGRESSION_FIXTURE_DIR)
    target_sources(opencv_world PRIVATE "${fixture_dir}/regression-language.c")
    get_property(regression_targets DIRECTORY PROPERTY BUILDSYSTEM_TARGETS)
    file(WRITE "${CMAKE_BINARY_DIR}/regression-targets.tsv" "")
    foreach(regression_target IN LISTS regression_targets)
      get_target_property(regression_type "${regression_target}" TYPE)
      file(APPEND "${CMAKE_BINARY_DIR}/regression-targets.tsv"
        "${regression_target}\t${regression_type}\n")
    endforeach()
  endfunction()
  # Set properties before the world's source-settings scan, without changing
  # source text or manually setting SKIP_PRECOMPILE_HEADERS in the fixture.
  set_source_files_properties("${OpenCV_SOURCE_DIR}/modules/core/src/matrix.cpp"
    PROPERTIES COMPILE_FLAGS "/DWORLD_PCH_REGRESSION_FLAGS=1")
  set_source_files_properties("${OpenCV_SOURCE_DIR}/modules/core/src/matrix_operations.cpp"
    PROPERTIES COMPILE_OPTIONS "/DWORLD_PCH_REGRESSION_OPTIONS=1")
  set_source_files_properties("${OpenCV_SOURCE_DIR}/modules/core/src/alloc.cpp"
    PROPERTIES COMPILE_DEFINITIONS WORLD_PCH_REGRESSION_DEFINITIONS=1)
endif()
