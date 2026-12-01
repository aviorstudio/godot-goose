cmake_minimum_required(VERSION 3.22)
project(godot_goose LANGUAGES C)

if(NOT CMAKE_SYSTEM_NAME STREQUAL "Linux" OR NOT CMAKE_SYSTEM_PROCESSOR STREQUAL "x86_64")
    message(FATAL_ERROR "The first milestone targets Linux x86-64.")
endif()

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
find_program(GOOSE_EXECUTABLE NAMES goose REQUIRED)
find_program(GODOT_EXECUTABLE NAMES godot godot4 REQUIRED)
find_package(Threads REQUIRED)
option(GODOT_EXPORT_TEST "Test a desktop export using the installed Godot export template" OFF)

set(generated "${CMAKE_CURRENT_BINARY_DIR}/generated")
set(demo "${CMAKE_CURRENT_BINARY_DIR}/mover")
file(MAKE_DIRECTORY "${generated}" "${demo}/bin")
foreach(file project.godot mover.gdextension mover.tscn export_presets.cfg tests/smoke.gd tests/smoke.tscn)
    configure_file("examples/mover/${file}" "${demo}/${file}" COPYONLY)
endforeach()
# Let a fresh editor load the staged extension at startup, before its first scan.
file(GENERATE OUTPUT "${demo}/.godot/extension_list.cfg" CONTENT "res://mover.gdextension\n")

add_custom_command(
    OUTPUT "${generated}/gdextension_interface.h"
    COMMAND "${GODOT_EXECUTABLE}" --headless --log-file "${generated}/godot.log" --dump-gdextension-interface
    DEPENDS "${GODOT_EXECUTABLE}"
    WORKING_DIRECTORY "${generated}"
    VERBATIM
)
add_custom_command(
    OUTPUT "${generated}/mover.c" "${generated}/mover.h"
    COMMAND "${GOOSE_EXECUTABLE}" --offline --standalone --header "${generated}/mover.h"
        -o "${generated}/mover.c" "${CMAKE_CURRENT_SOURCE_DIR}/examples/mover/mover.goose"
    DEPENDS "${GOOSE_EXECUTABLE}" godot.goose godot.build node2d.goose examples/mover/mover.goose
    VERBATIM
)

add_library(goose_mover SHARED
    native/godot_api.c
    examples/mover/extension.c
    "${generated}/gdextension_interface.h"
    "${generated}/mover.h"
    "${generated}/mover.c"
)
target_include_directories(goose_mover PRIVATE native "${generated}")
target_link_libraries(goose_mover PRIVATE Threads::Threads m ${CMAKE_DL_LIBS})
target_link_options(goose_mover PRIVATE LINKER:--no-undefined)
set_source_files_properties(native/godot_api.c examples/mover/extension.c PROPERTIES
    COMPILE_OPTIONS "-Wall;-Wextra;-Werror;-Wno-unused-parameter"
)
# Godot's lookup returns a generic function pointer to cast to each API signature.
set_property(SOURCE native/godot_api.c APPEND PROPERTY COMPILE_OPTIONS -Wno-cast-function-type)
set_target_properties(goose_mover PROPERTIES
    C_VISIBILITY_PRESET hidden
    LIBRARY_OUTPUT_DIRECTORY "${demo}/bin"
)

enable_testing()
add_test(NAME import_demo
    COMMAND "${GODOT_EXECUTABLE}" --headless --path "${demo}" --import
        --log-file "${generated}/import.log")
set_tests_properties(import_demo PROPERTIES
    FIXTURES_SETUP godot_import
    FAIL_REGULAR_EXPRESSION "ERROR:"
    TIMEOUT 30
)
add_test(NAME run_demo
    COMMAND "${GODOT_EXECUTABLE}" --headless --path "${demo}" --fixed-fps 60
        --scene res://tests/smoke.tscn --log-file "${generated}/smoke.log")
set_tests_properties(run_demo PROPERTIES
    FIXTURES_REQUIRED godot_import
    PASS_REGULAR_EXPRESSION "GooseMover smoke passed"
    FAIL_REGULAR_EXPRESSION "ERROR:"
    TIMEOUT 30
)

if(GODOT_EXPORT_TEST)
    set(export_dir "${CMAKE_CURRENT_BINARY_DIR}/export")
    file(MAKE_DIRECTORY "${export_dir}")
    add_test(NAME export_demo
        COMMAND "${GODOT_EXECUTABLE}" --headless --path "${demo}" --export-release "Linux Smoke"
            "${export_dir}/GooseMoverSmoke.x86_64" --log-file "${generated}/export.log")
    set_tests_properties(export_demo PROPERTIES
        FIXTURES_REQUIRED godot_import
        FIXTURES_SETUP godot_export
        FAIL_REGULAR_EXPRESSION "ERROR:"
        TIMEOUT 60
    )
    add_test(NAME run_export
        COMMAND "${export_dir}/GooseMoverSmoke.x86_64" --headless --fixed-fps 60
            --log-file "${generated}/export-smoke.log")
    set_tests_properties(run_export PROPERTIES
        FIXTURES_REQUIRED godot_export
        PASS_REGULAR_EXPRESSION "GooseMover smoke passed"
        FAIL_REGULAR_EXPRESSION "ERROR:"
        TIMEOUT 30
    )
endif()

include(cmake/GooseGodot.cmake)
goose_godot_add_project(goose_arena examples/arena/arena.goose "project.godot;arena.tscn;tests/smoke.gd;tests/smoke.tscn")
set(arena "${CMAKE_CURRENT_BINARY_DIR}/goose_arena")
add_test(NAME import_arena COMMAND "${GODOT_EXECUTABLE}" --headless --path "${arena}" --import
    --log-file "${arena}/import.log")
set_tests_properties(import_arena PROPERTIES FIXTURES_SETUP godot_arena FAIL_REGULAR_EXPRESSION "ERROR:" TIMEOUT 30)
add_test(NAME run_arena COMMAND "${GODOT_EXECUTABLE}" --headless --path "${arena}" --fixed-fps 60
    --scene res://tests/smoke.tscn --log-file "${arena}/smoke.log")
set_tests_properties(run_arena PROPERTIES FIXTURES_REQUIRED godot_arena
    PASS_REGULAR_EXPRESSION "Arena smoke passed" FAIL_REGULAR_EXPRESSION "ERROR:" TIMEOUT 30)
