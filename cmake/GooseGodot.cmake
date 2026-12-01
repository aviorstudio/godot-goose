include_guard(GLOBAL)

find_program(GOOSE_EXECUTABLE NAMES goose REQUIRED)
find_program(GODOT_EXECUTABLE NAMES godot_console godot Godot godot4 REQUIRED)
find_package(Threads REQUIRED)
option(GOOSE_DEBUG "Enable Goose runtime checks and native debug symbols" OFF)
if(GOOSE_DEBUG)
    execute_process(COMMAND "${GOOSE_EXECUTABLE}" --help OUTPUT_VARIABLE goose_help COMMAND_ERROR_IS_FATAL ANY)
    if(goose_help MATCHES "--debug-info")
        set(goose_debug_option -g)
    else()
        set(goose_debug_option --debug)
    endif()
endif()

string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" goose_processor)
if(CMAKE_SYSTEM_NAME STREQUAL "iOS" AND CMAKE_OSX_ARCHITECTURES STREQUAL "arm64")
    set(GOOSE_GODOT_PLATFORM iOS)
    set(GOOSE_GODOT_FEATURE ios.arm64.single)
elseif(ANDROID AND CMAKE_ANDROID_ARCH_ABI MATCHES "^(arm64-v8a|x86_64)$")
    set(GOOSE_GODOT_PLATFORM Android)
    if(CMAKE_ANDROID_ARCH_ABI STREQUAL "arm64-v8a")
        set(GOOSE_GODOT_FEATURE android.arm64.single)
    else()
        set(GOOSE_GODOT_FEATURE android.x86_64.single)
    endif()
elseif(WIN32 AND (goose_processor MATCHES "^(amd64|x86_64)$" OR CMAKE_GENERATOR_PLATFORM STREQUAL "x64"))
    set(GOOSE_GODOT_PLATFORM "Windows Desktop")
    set(GOOSE_GODOT_FEATURE windows.x86_64.single)
    set(GOOSE_GODOT_ARCH x86_64)
    set(GOOSE_GODOT_EXPORT_SUFFIX .exe)
elseif(APPLE AND goose_processor MATCHES "^(arm64|aarch64)$")
    set(GOOSE_GODOT_PLATFORM macOS)
    set(GOOSE_GODOT_FEATURE macos.arm64.single)
    # Godot's official macOS export archive contains universal engine binaries.
    set(GOOSE_GODOT_ARCH universal)
    set(GOOSE_GODOT_EXPORT_SUFFIX .app)
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND goose_processor STREQUAL "x86_64")
    set(GOOSE_GODOT_PLATFORM Linux)
    set(GOOSE_GODOT_FEATURE linux.x86_64.single)
    set(GOOSE_GODOT_ARCH x86_64)
    set(GOOSE_GODOT_EXPORT_SUFFIX .x86_64)
else()
    message(FATAL_ERROR "Supported targets are Linux x86-64, Windows x64, macOS arm64, Android arm64 or x86-64, and iOS arm64.")
endif()

# resources lists files to stage. PROJECT_DIR builds into an existing Godot project.
function(goose_godot_add_project target source resources)
    cmake_parse_arguments(PARSE_ARGV 3 GAME "HOT_RELOAD" "PROJECT_DIR" "")
    get_filename_component(source "${source}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
    get_filename_component(project_source "${source}" DIRECTORY)
    get_filename_component(binding "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/.." ABSOLUTE)
    set(engine_bindings "${binding}/src/goose/engine.goose")
    set(native_sources "${binding}/src/native")
    set(generated "${CMAKE_CURRENT_BINARY_DIR}/${target}-generated")
    if(DEFINED GAME_PROJECT_DIR)
        if(resources OR GAME_HOT_RELOAD)
            message(FATAL_ERROR "PROJECT_DIR cannot be used with staged resources or HOT_RELOAD.")
        endif()
        get_filename_component(project_dir "${GAME_PROJECT_DIR}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
        if(NOT EXISTS "${project_dir}/project.godot")
            message(FATAL_ERROR "PROJECT_DIR must contain project.godot: ${project_dir}")
        endif()
        set(extension_dir "${project_dir}/addons/${target}")
        set(library_dir "${generated}/bin")
    else()
        set(project_dir "${CMAKE_CURRENT_BINARY_DIR}/${target}")
        set(extension_dir "${project_dir}")
        set(library_dir "${extension_dir}/bin")
        foreach(resource IN LISTS resources)
            configure_file("${project_source}/${resource}" "${project_dir}/${resource}" COPYONLY)
        endforeach()
        file(GENERATE OUTPUT "${project_dir}/.godot/extension_list.cfg" CONTENT "res://${target}.gdextension\n")
        if(NOT CMAKE_CROSSCOMPILING AND NOT "export_presets.cfg" IN_LIST resources)
            set(export_platform "${GOOSE_GODOT_PLATFORM}")
            set(export_arch "${GOOSE_GODOT_ARCH}")
            set(export_id "${target}")
            configure_file("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/export_presets.cfg.in"
                "${project_dir}/export_presets.cfg" @ONLY)
        endif()
    endif()
    file(MAKE_DIRECTORY "${generated}" "${extension_dir}/bin")
    if(NOT GAME_HOT_RELOAD AND NOT DEFINED GAME_PROJECT_DIR)
        file(GENERATE OUTPUT "${extension_dir}/${target}.gdextension" CONTENT
            "[configuration]\nentry_symbol = \"goose_project_init\"\ncompatibility_minimum = \"4.7\"\n\n[libraries]\n${GOOSE_GODOT_FEATURE} = \"res://bin/$<TARGET_FILE_NAME:${target}>\"\n")
    endif()

    add_custom_command(
        OUTPUT "${generated}/gdextension_interface.h"
        COMMAND "${GODOT_EXECUTABLE}" --headless --log-file "${generated}/godot.log" --dump-gdextension-interface
        DEPENDS "${GODOT_EXECUTABLE}"
        WORKING_DIRECTORY "${generated}"
        VERBATIM
    )
    add_custom_command(
        OUTPUT "${generated}/engine_methods.h" "${generated}/script_virtuals.h"
        COMMAND "${GODOT_EXECUTABLE}" --headless --log-file "${generated}/api.log" --dump-extension-api
        COMMAND "${GOOSE_EXECUTABLE}" run "${binding}/tools/bindgen.goose" --
            "${generated}/extension_api.json" "${generated}/engine_methods.h" "${generated}/engine.goose"
            "${generated}/script_virtuals.h"
        COMMAND "${CMAKE_COMMAND}" -E compare_files "${generated}/engine.goose" "${engine_bindings}"
        DEPENDS "${GODOT_EXECUTABLE}" "${GOOSE_EXECUTABLE}" "${binding}/tools/bindgen.goose" "${engine_bindings}"
        WORKING_DIRECTORY "${generated}"
        VERBATIM
    )

    file(GLOB_RECURSE project_goose CONFIGURE_DEPENDS "${project_source}/*.goose")
    file(GLOB_RECURSE binding_goose CONFIGURE_DEPENDS "${binding}/src/goose/*.goose")
    set(goose_options)
    if(GOOSE_DEBUG)
        list(APPEND goose_options "${goose_debug_option}")
    endif()
    file(CONFIGURE OUTPUT "${generated}/goose-options" CONTENT "${goose_options}\n")
    add_custom_target(${target}_check
        COMMAND "${GOOSE_EXECUTABLE}" check --offline --diagnostics json "${source}"
        VERBATIM
    )
    add_custom_command(
        OUTPUT "${generated}/game.c" "${generated}/game.h"
        COMMAND "${GOOSE_EXECUTABLE}" --offline --standalone ${goose_options} --header "${generated}/game.h"
            -o "${generated}/game.c" "${source}"
        DEPENDS "${GOOSE_EXECUTABLE}" ${project_goose} ${binding_goose}
            "${binding}/godot.goose" "${binding}/godot.build" "${generated}/goose-options"
        VERBATIM
    )
    add_library(${target} SHARED
        "${native_sources}/godot_api.c"
        "${native_sources}/host.c"
        "${native_sources}/scripts.c"
        "${native_sources}/values.c"
        "${generated}/gdextension_interface.h"
        "${generated}/engine_methods.h"
        "${generated}/script_virtuals.h"
        "${generated}/game.c"
    )
    target_include_directories(${target} PRIVATE "${native_sources}" "${generated}")
    target_link_libraries(${target} PRIVATE Threads::Threads ${CMAKE_DL_LIBS})
    if(GOOSE_DEBUG)
        if(MSVC)
            set_source_files_properties("${generated}/game.c" PROPERTIES COMPILE_OPTIONS "/Od;/Zi")
            target_link_options(${target} PRIVATE /DEBUG)
        else()
            set_source_files_properties("${generated}/game.c" PROPERTIES COMPILE_OPTIONS "-O0;-g")
        endif()
        if(NOT GAME_HOT_RELOAD)
            target_compile_definitions(${target} PRIVATE GOOSE_SCRIPT_DEBUG=1)
        endif()
    endif()
    if(UNIX)
        target_link_libraries(${target} PRIVATE m)
    endif()
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        target_link_options(${target} PRIVATE LINKER:--no-undefined)
    endif()
    set_target_properties(${target} PROPERTIES
        C_STANDARD 11
        C_STANDARD_REQUIRED ON
        C_VISIBILITY_PRESET hidden
        LIBRARY_OUTPUT_DIRECTORY "$<1:${library_dir}>"
        RUNTIME_OUTPUT_DIRECTORY "$<1:${library_dir}>"
    )
    if(DEFINED GAME_PROJECT_DIR)
        # Load the new extension at editor startup. Godot 4.7.2 can crash when
        # a first headless import loads a GDExtension during the filesystem scan.
        file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/${target}-tools"
            "${CMAKE_COMMAND}\n${GOOSE_EXECUTABLE}\n${source}\n")
        add_custom_target(${target}_register ALL
            COMMAND "${CMAKE_COMMAND}" "-DPROJECT=${project_dir}" "-DTARGET=${target}"
                "-DLIBRARY=$<TARGET_FILE:${target}>" "-DFEATURE=${GOOSE_GODOT_FEATURE}"
                -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/RegisterExtension.cmake"
            VERBATIM
        )
        add_dependencies(${target}_register ${target})
    endif()
    if(GAME_HOT_RELOAD)
        target_compile_definitions(${target} PRIVATE GOOSE_NATIVE_HOT_RELOAD=1)
        add_custom_command(TARGET ${target} POST_BUILD
            COMMAND "${CMAKE_COMMAND}" "-DLIBRARY=$<TARGET_FILE:${target}>" "-DDESTINATION=${project_dir}"
                "-DTARGET=${target}" "-DFEATURE=${GOOSE_GODOT_FEATURE}" "-DRESOURCE_DIR=res://" -DRELOADABLE=ON
                -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/StageReload.cmake"
            VERBATIM
        )
    endif()
endfunction()
