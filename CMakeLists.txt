cmake_minimum_required(VERSION 3.20)
project(RaytracingOneWeekend LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)

# ─── Main executable ─────────────────────────────────────────────────
add_executable(RaytracingOneWeekend
    main.cpp
    MetalRenderer.cpp
    MetalRenderer.hpp
    SharedTypes.hpp
)

# ─── metal-cpp include path ──────────────────────────────────────────
target_include_directories(RaytracingOneWeekend PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/metal-cpp"
)

# ─── Copy Metal shader source next to executable for runtime compilation ─
add_custom_command(TARGET RaytracingOneWeekend POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
        "${CMAKE_CURRENT_SOURCE_DIR}/raytracing.metal"
        "$<TARGET_FILE_DIR:RaytracingOneWeekend>/raytracing.metal"
    COMMENT "Copying Metal shader source to build directory"
)

# Also copy SharedTypes.hpp since the shader #includes it
add_custom_command(TARGET RaytracingOneWeekend POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
        "${CMAKE_CURRENT_SOURCE_DIR}/SharedTypes.hpp"
        "$<TARGET_FILE_DIR:RaytracingOneWeekend>/SharedTypes.hpp"
    COMMENT "Copying SharedTypes.hpp to build directory"
)

# ─── Link Metal and Foundation frameworks ─────────────────────────────
target_link_libraries(RaytracingOneWeekend PRIVATE
    "-framework Metal"
    "-framework Foundation"
)
