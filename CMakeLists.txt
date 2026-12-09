cmake_minimum_required(VERSION 3.22)
project(godot_goose LANGUAGES C)

include(cmake/GooseGodot.cmake)
option(GODOT_EXPORT_TEST "Verify exports using installed Godot export templates" OFF)

goose_godot_add_project(mover examples/mover/mover.goose "project.godot;mover.tscn")
goose_godot_add_project(arena examples/arena/arena.goose
    "project.godot;arena.tscn;projectile.tscn;projectile.goose;launch_settings.tres")
set(playable_examples pong tetris mario zelda)
foreach(game IN LISTS playable_examples)
    goose_godot_add_project(${game} examples/${game}/${game}.goose "project.godot;game.tscn")
endforeach()
goose_godot_add_project(integration tests/integration/fixture.goose
    "project.godot;test_driver.gd;test_driver.tscn;child.tscn;attached.goose;fixture.goose")

enable_testing()

foreach(target IN ITEMS mover arena ${playable_examples} integration)
    set(project_dir "${CMAKE_CURRENT_BINARY_DIR}/${target}")
    set(logs "${CMAKE_CURRENT_BINARY_DIR}/${target}-generated")
    add_test(NAME import_${target} COMMAND "${GODOT_EXECUTABLE}" --headless --path "${project_dir}" --import
        --log-file "${logs}/import.log")
    set_tests_properties(import_${target} PROPERTIES FIXTURES_SETUP ${target}_import
        FAIL_REGULAR_EXPRESSION "ERROR:" TIMEOUT 90)

    add_test(NAME run_${target} COMMAND "${CMAKE_COMMAND}" "-DARTIFACT=${GODOT_EXECUTABLE}"
        "-DPROJECT_DIR=${project_dir}" "-DLOG=${logs}/run.log" "-DINTEGRATION=$<STREQUAL:${target},integration>"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/tests/run_game.cmake")
    set_tests_properties(run_${target} PROPERTIES FIXTURES_REQUIRED ${target}_import TIMEOUT 45)

    if(GODOT_EXPORT_TEST)
        set(export_dir "${CMAKE_CURRENT_BINARY_DIR}/export/${target}")
        file(MAKE_DIRECTORY "${export_dir}")
        set(artifact "${export_dir}/${target}${GOOSE_GODOT_EXPORT_SUFFIX}")
        add_test(NAME export_${target} COMMAND "${GODOT_EXECUTABLE}" --headless --path "${project_dir}"
            --export-release Desktop "${artifact}" --log-file "${logs}/export.log")
        set_tests_properties(export_${target} PROPERTIES FIXTURES_REQUIRED ${target}_import
            FIXTURES_SETUP ${target}_export FAIL_REGULAR_EXPRESSION "ERROR:" TIMEOUT 180)
        add_test(NAME run_${target}_export COMMAND "${CMAKE_COMMAND}" "-DARTIFACT=${artifact}"
            "-DLOG=${logs}/export-run.log" "-DINTEGRATION=$<STREQUAL:${target},integration>"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/tests/run_game.cmake")
        set_tests_properties(run_${target}_export PROPERTIES FIXTURES_REQUIRED ${target}_export TIMEOUT 45)
    endif()
endforeach()

add_test(NAME mover_reentry COMMAND "${GODOT_EXECUTABLE}" --headless --fixed-fps 60
    --path "${CMAKE_CURRENT_BINARY_DIR}/mover" --script "${CMAKE_CURRENT_SOURCE_DIR}/tests/mover_reentry.gd"
    --log-file "${CMAKE_CURRENT_BINARY_DIR}/mover-generated/reentry.log")
set_tests_properties(mover_reentry PROPERTIES FIXTURES_REQUIRED mover_import TIMEOUT 45
    PASS_REGULAR_EXPRESSION "Mover re-entry passed" FAIL_REGULAR_EXPRESSION "ERROR:")

add_test(NAME script_debugger COMMAND "${GODOT_EXECUTABLE}" --headless
    --path "${CMAKE_CURRENT_BINARY_DIR}/integration"
    --script "${CMAKE_CURRENT_SOURCE_DIR}/tests/integration/debugger_probe.gd"
    --log-file "${CMAKE_CURRENT_BINARY_DIR}/integration-generated/debugger.log")
set_tests_properties(script_debugger PROPERTIES FIXTURES_REQUIRED integration_import TIMEOUT 45
    PASS_REGULAR_EXPRESSION "Goose debugger integration passed" FAIL_REGULAR_EXPRESSION "ERROR:")

option(GODOT_RELOAD_TEST "Verify native reload in the Godot editor" OFF)
if(GODOT_RELOAD_TEST)
    goose_godot_add_project(reload_check tests/reload/fixture.goose
        "project.godot;addons/reload_check/plugin.cfg;addons/reload_check/plugin.gd" HOT_RELOAD)
    goose_godot_add_project(reload_candidate tests/reload/candidate.goose "")
    add_test(NAME native_reload COMMAND "${CMAKE_COMMAND}" "-DGODOT=${GODOT_EXECUTABLE}"
        "-DPROJECT=${CMAKE_CURRENT_BINARY_DIR}/reload_check"
        "-DSCRATCH=${CMAKE_CURRENT_BINARY_DIR}/reload-scratch"
        "-DLOG=${CMAKE_CURRENT_BINARY_DIR}/reload.log"
        "-DCANDIDATE=$<TARGET_FILE:reload_candidate>"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/tests/run_reload.cmake")
    set_tests_properties(native_reload PROPERTIES TIMEOUT 75)
endif()

add_test(NAME toolchain_diagnostics COMMAND "${CMAKE_COMMAND}" "-DGOOSE=${GOOSE_EXECUTABLE}"
    "-DBINDGEN=${CMAKE_CURRENT_SOURCE_DIR}/tools/bindgen.goose"
    "-DFIXTURES=${CMAKE_CURRENT_SOURCE_DIR}/tests/toolchain" "-DOUTPUT=${CMAKE_CURRENT_BINARY_DIR}"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/tests/toolchain/check_errors.cmake")
set_tests_properties(toolchain_diagnostics PROPERTIES TIMEOUT 45)

foreach(mode new existing)
    add_test(NAME setup_${mode}_project COMMAND "${CMAKE_COMMAND}"
        "-DSETUP=${CMAKE_CURRENT_SOURCE_DIR}/tools/setup.cmake"
        "-DOUTPUT=${CMAKE_CURRENT_BINARY_DIR}" "-DMODE=${mode}"
        "-DGOOSE=${GOOSE_EXECUTABLE}" "-DGODOT=${GODOT_EXECUTABLE}"
        "-DGENERATOR=${CMAKE_GENERATOR}" "-DPLATFORM=${CMAKE_GENERATOR_PLATFORM}"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/tests/toolchain/setup_project.cmake")
    set_tests_properties(setup_${mode}_project PROPERTIES TIMEOUT 150)
endforeach()

option(GODOT_BENCH "Build the benchmark extension" OFF)
if(GODOT_BENCH)
    goose_godot_add_project(bench benchmarks/bench.goose "")
endif()
