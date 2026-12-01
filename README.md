# godot-goose

Godot 4 bindings for [Goose](https://github.com/aardappel/goose). Define classes, properties, signals, and game behavior in Goose. The CMake helper builds the shared GDExtension with the library's native adapter.

## Build and run

Use Goose `v2026.4`, the official single-precision Godot `4.7.2`, CMake 3.22 or later, and a C compiler. The desktop targets are Linux x86-64, Windows x64, and macOS arm64. Put the compilers on your PATH or pass absolute paths as `GOOSE_EXECUTABLE` and `GODOT_EXECUTABLE`.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
godot --path build/arena
```

- [Mover](examples/mover) is the smallest starter project. Two Goose nodes use independent state and expose speed and a signal in the Inspector.
- [Arena](examples/arena) loads a configurable projectile scene, launches it with Space, and removes it when a timer expires. The launch settings are a Goose-backed resource that can be edited in Godot.

Open the staged `project.godot` in `build/mover` or `build/arena`. Edit the source projects under `examples/` and rebuild to copy them into the staged projects. The generated `Desktop` preset exports the current platform. On macOS it packages the arm64 binding with Godot's official universal export template.

## Use it in another project

Import the binding package in your Goose entry point with `import godot from "path/to/godot-goose";`. The package entry point loads the full binding API. Copy the registration and event callbacks from [the mover](examples/mover/mover.goose). Include the CMake helper from your checkout and pass your Goose entry point and the project files to stage.

```cmake
cmake_minimum_required(VERSION 3.22)
project(my_game LANGUAGES C)
include(path/to/godot-goose/cmake/GooseGodot.cmake)
goose_godot_add_project(my_game game.goose "project.godot;main.tscn")
```

Use one Goose entry point per extension and register its classes and compiled scripts there. Node handles store IDs and resolve them before use. Engine values are scoped to a callback. Retain a value before storing it across callbacks, and release it with its owner. Calls into the engine and Goose game callbacks run on the scene thread.

[The typed engine wrappers](src/goose/engine.goose) are generated from Godot's `extension_api.json`. The build checks that regeneration matches the package. The package also provides conversion for vectors, color, UTF-8 strings, scene paths, Variants, arrays, dictionaries, and packed bytes.

## Repository layout

- [`src/goose/`](src/goose) contains the bindings and generated engine wrappers.
- [`src/native/`](src/native) contains the C adapter for Godot's GDExtension ABI.
- [`cmake/`](cmake) contains the project build helper. [`tools/`](tools) contains the Goose binding generator and CI installer.
- [`examples/`](examples) contains playable projects. [`tests/`](tests) contains dedicated test projects and fixtures.

Goose loads [`godot.goose`](godot.goose) and [`godot.build`](godot.build) from the package root. CMake starts at [`CMakeLists.txt`](CMakeLists.txt).

## Editing and reload

Run `cmake --build build --target arena_check` for JSON compiler diagnostics. Rebuild the extension after changing code. Pass `HOT_RELOAD` to the project helper for projects that register native classes. The build stages each revision at a distinct library path. Reload the `.gdextension` with `GDExtensionManager.reload_extension` from an editor script. Godot restores saved properties when the library reloads, and Goose starts with fresh runtime state.

Attachable scripts use build-time compilation. Import the script from your Goose entry point, register its resource path and base class with `define_script`, and list the file among the staged resources. The binding dispatches registered lifecycle callbacks to Goose. Rebuild and restart after changing an attached script. The editor reports when the source differs from the compiled copy.

## Tests

`tests/` contains independent Godot projects and fixtures for the binding. The integration suite covers lifecycle callbacks, typed properties, signal delivery and disconnection, freed handles, resource ownership and serialization, engine calls, interop values, and attachable scripts. CTest also launches the standalone examples.

Install the matching Godot export template to run the exported-game checks. Enable the separate editor reload fixture to test replacing a native library while an object is live.

```sh
cmake -S . -B build -DGODOT_EXPORT_TEST=ON -DGODOT_RELOAD_TEST=ON
cmake --build build --config Release --parallel
ctest --test-dir build -C Release --output-on-failure
```
