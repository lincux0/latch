# The Flutter tooling requires that developers have a version of Visual Studio
# installed that includes CMake 3.14 or later. You should not increase this
# version, as doing so will cause the plugin to fail to compile for some
# customers of the plugin.
cmake_minimum_required(VERSION 3.14)

# Project-level configuration.
set(PROJECT_NAME "latch_core")
project(${PROJECT_NAME} LANGUAGES CXX)

include("../cargokit/cmake/cargokit.cmake")
if(NOT DEFINED LATCH_RUST_MANIFEST_DIR)
  get_filename_component(LATCH_RUST_MANIFEST_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../rust" ABSOLUTE)
endif()
get_filename_component(LATCH_RUST_MANIFEST_DIR "${LATCH_RUST_MANIFEST_DIR}" ABSOLUTE)
file(RELATIVE_PATH LATCH_RUST_MANIFEST_RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" "${LATCH_RUST_MANIFEST_DIR}")
message(STATUS "Latch Rust manifest relative path: ${LATCH_RUST_MANIFEST_RELATIVE}")
apply_cargokit(${PROJECT_NAME} "${LATCH_RUST_MANIFEST_RELATIVE}" latch_core "")

# List of absolute paths to libraries that should be bundled with the plugin.
# This list could contain prebuilt libraries, or libraries created by an
# external build triggered from this build file.
set(latch_core_bundled_libraries
  "${${PROJECT_NAME}_cargokit_lib}"
  PARENT_SCOPE
)
