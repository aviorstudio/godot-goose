include_guard(GLOBAL)

find_program(GOOSE_EXECUTABLE NAMES goose REQUIRED)
find_program(GODOT_EXECUTABLE NAMES godot godot4 REQUIRED)
find_package(Threads REQUIRED)

# source is the Goose entry point. resources lists the files in the staged Godot project.
function(goose_godot_add_project target source resources)
    get_filename_component(source "${source}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
    get_filename_component(project_source "${source}" DIRECTORY)
    get_filename_component(binding "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/.." ABSOLUTE)
    set(generated "${CMAKE_CURRENT_BINARY_DIR}/${target}-generated")
    set(project_dir "${CMAKE_CURRENT_BINARY_DIR}/${target}")
    file(MAKE_DIRECTORY "${generated}" "${project_dir}/bin")
    foreach(resource IN LISTS resources)
        configure_file("${project_source}/${resource}" "${project_dir}/${resource}" COPYONLY)
    endforeach()
    file(GENERATE OUTPUT "${project_dir}/.godot/extension_list.cfg" CONTENT "res://game.gdextension\n")
    file(GENERATE OUTPUT "${project_dir}/game.gdextension" CONTENT
        "[configuration]\nentry_symbol = \"goose_project_init\"\ncompatibility_minimum = \"4.7.2\"\n\n[libraries]\nlinux.x86_64.single = \"res://bin/lib${target}.so\"\n")

    add_custom_command(
        OUTPUT "${generated}/gdextension_interface.h"
        COMMAND "${GODOT_EXECUTABLE}" --headless --log-file "${generated}/godot.log" --dump-gdextension-interface
        DEPENDS "${GODOT_EXECUTABLE}"
        WORKING_DIRECTORY "${generated}"
        VERBATIM
    )

    file(GLOB_RECURSE project_goose CONFIGURE_DEPENDS "${project_source}/*.goose")
    file(GLOB binding_goose CONFIGURE_DEPENDS "${binding}/*.goose")
    add_custom_command(
        OUTPUT "${generated}/game.c" "${generated}/game.h"
        COMMAND "${GOOSE_EXECUTABLE}" --offline --standalone --header "${generated}/game.h"
            -o "${generated}/game.c" "${source}"
        DEPENDS "${GOOSE_EXECUTABLE}" ${project_goose} ${binding_goose} "${binding}/godot.build"
        VERBATIM
    )
    add_library(${target} SHARED
        "${binding}/native/godot_api.c"
        "${binding}/native/host.c"
        "${generated}/gdextension_interface.h"
        "${generated}/game.c"
    )
    target_include_directories(${target} PRIVATE "${binding}/native" "${generated}")
    target_link_libraries(${target} PRIVATE Threads::Threads m ${CMAKE_DL_LIBS})
    target_link_options(${target} PRIVATE LINKER:--no-undefined)
    set_target_properties(${target} PROPERTIES
        C_STANDARD 11
        C_STANDARD_REQUIRED ON
        C_VISIBILITY_PRESET hidden
        LIBRARY_OUTPUT_DIRECTORY "${project_dir}/bin"
    )
endfunction()
