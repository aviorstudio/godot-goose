cmake_minimum_required(VERSION 3.20)
project(cpp_bench LANGUAGES CXX)

# godot-cpp checkout (not vendored); API dump directory holds extension_api.json + gdextension_interface.h
set(GODOT_CPP_DIR "$ENV{HOME}/.cache/gg-bench/godot-cpp" CACHE PATH "godot-cpp checkout")
set(GODOT_API_DIR "$ENV{HOME}/.cache/gg-bench/dump" CACHE PATH "directory with the engine's extension_api.json (from godot --dump-extension-api)")

set(GODOTCPP_TARGET template_release CACHE STRING "" FORCE)
# godot-cpp master reads the interface from gdextension_interface.json, which Godot 4.7.2 cannot dump
# (only the .h); use the checkout's own json (additive; unresolved newer functions are never called).
set(GODOTCPP_GDEXTENSION_DIR "${GODOT_CPP_DIR}/gdextension" CACHE PATH "" FORCE)
set(GODOTCPP_CUSTOM_API_FILE "${GODOT_API_DIR}/extension_api.json" CACHE FILEPATH "" FORCE)
add_subdirectory("${GODOT_CPP_DIR}" godot-cpp)

add_library(bench SHARED src/bench.cpp src/register.cpp)
target_link_libraries(bench PRIVATE godot-cpp)
set_target_properties(bench PROPERTIES CXX_STANDARD 17 CXX_VISIBILITY_PRESET hidden
    POSITION_INDEPENDENT_CODE ON OUTPUT_NAME cppbench)
