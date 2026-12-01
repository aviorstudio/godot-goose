cmake_minimum_required(VERSION 3.22)

set(project "${OUTPUT}/setup ${MODE} project")
set(addon "${project}/addons/goose_game")
set(cache "${project}/.godot/extension_list.cfg")
set(extension "res://addons/goose_game/goose_game.gdextension")
file(REMOVE_RECURSE "${project}")

function(setup)
    execute_process(COMMAND "${CMAKE_COMMAND}" "-DPROJECT_DIR=${project}"
        "-DGOOSE_EXECUTABLE=${GOOSE}" "-DGODOT_EXECUTABLE=${GODOT}"
        "-DCMAKE_GENERATOR=${GENERATOR}" "-DCMAKE_GENERATOR_PLATFORM=${PLATFORM}" -P "${SETUP}"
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
    setup()
    file(READ "${addon}/game.goose" current_source)
    file(READ "${cache}" entries)
    if(NOT current_source STREQUAL edited_source)
        message(FATAL_ERROR "Rerunning setup replaced the Goose source.")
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
