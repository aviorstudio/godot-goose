cmake_minimum_required(VERSION 3.22)

set(project "${OUTPUT}/setup ${MODE} project")
set(addon "${project}/addons/goose_game")
set(cache "${project}/.godot/extension_list.cfg")
set(extension "res://addons/goose_game/goose_game.gdextension")
file(REMOVE_RECURSE "${project}")

function(setup)
    execute_process(COMMAND "${CMAKE_COMMAND}" "-DPROJECT_DIR=${project}"
        "-DGOOSE_EXECUTABLE=${GOOSE}" "-DGODOT_EXECUTABLE=${GODOT}"
        "-DCMAKE_GENERATOR=${GENERATOR}" "-DCMAKE_GENERATOR_PLATFORM=${PLATFORM}" ${ARGN} -P "${SETUP}"
        RESULT_VARIABLE status OUTPUT_VARIABLE output ERROR_VARIABLE errors)
    if(NOT status EQUAL 0)
        message(FATAL_ERROR "Could not set up project (${status})\n${output}\n${errors}")
    endif()
endfunction()

if(MODE STREQUAL "existing")
    set(config [=[config_version=5

[application]
config/name="Existing Godot Project"
run/main_scene="res://existing.tscn"
]=])
    set(scene [=[[gd_scene format=3]

[ext_resource type="Script" path="res://existing.gd" id="1"]

[node name="Existing" type="Node"]
script = ExtResource("1")
]=])
    file(WRITE "${project}/project.godot" "${config}")
    file(WRITE "${project}/existing.tscn" "${scene}")
    file(WRITE "${project}/existing.gd" [=[extends Node

func _ready() -> void:
    var goose_label := ClassDB.instantiate("GooseGame") as Label
    add_child(goose_label)
    assert(goose_label.text == "Hello from Goose!")
]=])
    set(previous_extension "res://addons/keep/keep.gdextension")
    file(WRITE "${cache}" "${previous_extension}")
endif()

setup()
file(READ "${cache}" entries)
if(MODE STREQUAL "existing")
    file(READ "${project}/project.godot" current_config)
    file(READ "${project}/existing.tscn" current_scene)
    if(NOT current_config STREQUAL config OR NOT current_scene STREQUAL scene
        OR NOT entries STREQUAL "${previous_extension}\n${extension}\n")
        message(FATAL_ERROR "Setup altered existing project files or extension entries.")
    endif()
    file(WRITE "${cache}" "${extension}\n")
    file(APPEND "${addon}/game.goose" "\n// User edit\n")
    file(READ "${addon}/game.goose" edited_source)
    setup(-DGOOSE_DEBUG=ON)
    file(READ "${addon}/game.goose" current_source)
    file(READ "${cache}" entries)
    if(NOT current_source STREQUAL edited_source)
        message(FATAL_ERROR "Rerunning setup replaced the Goose source.")
    endif()
    file(STRINGS "${project}/.godot/goose-build/goose_game-generated/game.c" debug_flag REGEX "^#define GS_DEBUG 1$")
    if(NOT debug_flag)
        message(FATAL_ERROR "The debug build did not enable Goose runtime checks.")
    endif()
endif()
if(NOT entries STREQUAL "${extension}\n")
    message(FATAL_ERROR "Expected one registered Goose extension, got ${entries}")
endif()

execute_process(COMMAND "${GODOT}" --headless --path "${project}" --import
    --log-file "${project}/.godot/import.log"
    RESULT_VARIABLE status OUTPUT_VARIABLE output ERROR_VARIABLE errors)
if(NOT status EQUAL 0 OR "${output}\n${errors}" MATCHES "ERROR:")
    message(FATAL_ERROR "Godot import failed (${status})\n${output}\n${errors}")
endif()
execute_process(COMMAND "${GODOT}" --headless --path "${project}" --quit-after 10
    --log-file "${project}/.godot/run.log"
    RESULT_VARIABLE status OUTPUT_VARIABLE output ERROR_VARIABLE errors)
if(NOT status EQUAL 0 OR "${output}\n${errors}" MATCHES "ERROR:" OR NOT output MATCHES "Hello from Goose!")
    message(FATAL_ERROR "The generated extension did not run (${status})\n${output}\n${errors}")
endif()

if(MODE STREQUAL "new")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/editor_attached.goose" DESTINATION "${addon}")
    file(READ "${addon}/game.goose" game)
    string(REGEX MATCH "^[^\n]+" godot_import "${game}")
    file(WRITE "${addon}/game.goose" "${godot_import}\n" [=[
import .editor_attached;

export fn goose_project_register() -> bool {
    godot::define_class(1, "GooseGame", "Label", godot::READY_MASK) &&
        godot::define_script(2, "res://addons/goose_game/editor_attached.goose", "Node",
            embed_file("editor_attached.goose"), godot::READY_MASK)
}

export fn goose_project_event(class_id: i64, id: u64, event: i64, delta: f64, method: i64) {
    guard event == godot::READY else { return; }
    if class_id == 2 { editor_attached::ready(); } else { print("Hello from Goose!"); }
}
]=])
    file(WRITE "${project}/main.tscn" [=[[gd_scene format=3]

[ext_resource type="Script" path="res://addons/goose_game/editor_attached.goose" id="1"]

[node name="Main" type="GooseGame"]

[node name="Attached" type="Node" parent="."]
script = ExtResource("1")
]=])
    setup()
    file(MAKE_DIRECTORY "${project}/addons/editor_build_test")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/editor_build.gd" DESTINATION "${project}/addons/editor_build_test")
    file(WRITE "${project}/addons/editor_build_test/plugin.cfg"
        "[plugin]\nname=\"Editor build test\"\nscript=\"editor_build.gd\"\n")
    file(READ "${project}/project.godot" config)
    string(REPLACE [[PackedStringArray("res://addons/goose_game/plugin.cfg")]]
        [[PackedStringArray("res://addons/goose_game/plugin.cfg", "res://addons/editor_build_test/plugin.cfg")]]
        config "${config}")
    file(WRITE "${project}/project.godot" "${config}")
    execute_process(COMMAND "${GODOT}" --headless --editor --path "${project}"
        --log-file "${project}/.godot/editor.log" TIMEOUT 50
        RESULT_VARIABLE status OUTPUT_VARIABLE output ERROR_VARIABLE errors)
    if(NOT status STREQUAL "0" OR NOT output MATCHES "Editor build integration passed"
        OR NOT errors MATCHES "game\\.goose:[0-9]+:[0-9]+:")
        message(FATAL_ERROR "Editor build or diagnostic failed (${status})\n${output}\n${errors}")
    endif()
    execute_process(COMMAND "${GODOT}" --headless --path "${project}" --quit-after 10
        --log-file "${project}/.godot/after-rebuild.log"
        RESULT_VARIABLE status OUTPUT_VARIABLE output ERROR_VARIABLE errors)
    if(NOT status STREQUAL "0" OR "${output}\n${errors}" MATCHES "ERROR:"
        OR NOT output MATCHES "Rebuilt from the editor!" OR NOT output MATCHES "Attached revision two")
        message(FATAL_ERROR "Godot did not load the rebuilt extension\n${output}\n${errors}")
    endif()
endif()
