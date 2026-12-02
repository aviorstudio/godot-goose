# godot-goose

Godot 4 bindings for [Goose](https://github.com/aardappel/goose). Define classes, properties, signals, and game behavior in Goose. The CMake helper builds the shared GDExtension with the library's native adapter.

The public API, type conversions, and binding generator live in Goose. The C adapter calls Godot's function pointers, supplies engine callbacks, and manages native value lifetimes. Game projects use the adapter through the Goose API.

[Read the setup guide with diagrams and examples](https://aviorstudio.github.io/godot-goose/).

## Start a Godot project

Install a C toolchain for your platform. Use GCC or Clang on Linux x86-64, Visual Studio 2022 Build Tools with **Desktop development with C++** on Windows x64, or Xcode Command Line Tools on macOS arm64. Write game code in Goose.

Install mise 2026.9.12 or later and run these commands from the repository checkout. Mise installs the same versions of Goose, Godot, CMake, and Ninja as CI. [Toolchain lockfile](mise.lock)

```sh
mise trust
mise install
mise run setup ../my-game
```

For direct CMake setup, install Goose `v2026.4`, official single-precision Godot `4.7.2`, and CMake 3.22 or later. Put Goose and Godot on your PATH or supply their absolute paths as `GOOSE_EXECUTABLE` and `GODOT_EXECUTABLE`.

```sh
cmake -DPROJECT_DIR=../my-game -P tools/setup.cmake
```

Open `../my-game/project.godot` in Godot and press **Run Project**. To launch the editor installed by mise, run `mise exec -- godot --editor --path ../my-game` with `Godot` as the executable name on macOS. The starter shows “Hello from Goose!” on screen. Edit `addons/goose_game/game.goose` for game code. **Run Project** builds the latest changes and shows Goose compiler diagnostics with source locations in the Output panel.

Pass the directory of an existing `project.godot` to the setup command to add Goose. Enable **Goose Build** in **Project Settings → Plugins** for automatic builds. Add a `GooseGame` node to any scene to try it. Setup creates the build configuration and keeps existing scenes, project settings, and Goose source files.

The minimum Godot version is 4.7. CI builds against 4.7.2 and also runs the Linux integration project on 4.7 and 4.8 RC1.

## Run the examples

Run the CMake commands through `mise exec -- cmake` to use the pinned toolchain.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
godot --path build/arena
```

- [Mover](examples/mover) is the smallest starter project. Two Goose nodes use independent state and expose speed and a signal in the Inspector.
- [Arena](examples/arena) loads a configurable projectile scene, launches it with Space, and removes it when a timer expires. The launch settings are a Goose-backed resource that can be edited in Godot.
- [Pong](examples/rally) is a first-to-seven paddle match with angle-based returns. Press **2** to switch between the CPU and local two-player modes. Use up and down for the first paddle, **W** and **S** for the second paddle, and **Space** to serve.
- [Tetris](examples/circuit) is an eight-column falling-piece puzzle with a landing guide, a next-piece preview, and row-clear bonuses. Use the arrows to move and rotate, **Space** to drop, and **C** to hold or swap a piece.
- [Mario](examples/ridge) is a scrolling platformer with lantern checkpoints and stompable patrols. Use left and right to run. Tap **Space** for a short jump or hold it for a higher one.
- [Zelda](examples/beacon) is a top-down maze with patrols, checkpoints, and a gate powered by three beacons. Use the arrows to move, **Space** to interact, and **X** to strike in the direction you are facing.

Open the staged `project.godot` in `build/<example-directory>`. Press **R** to restart any of the four games. Edit the source projects under `examples/` and rebuild to copy them into the staged projects. The generated `Desktop` preset exports the current platform. On macOS it packages the arm64 binding with Godot's official universal export template.

## Integrate a custom build

Import the binding package in your Goose entry point with `import godot from "path/to/godot-goose";`. The package entry point loads the full binding API. Copy the registration and event callbacks from [the mover](examples/mover/mover.goose). Include the CMake helper from your checkout and pass your Goose entry point and the project files to stage.

```cmake
cmake_minimum_required(VERSION 3.22)
project(my_game LANGUAGES C)
include(path/to/godot-goose/cmake/GooseGodot.cmake)
goose_godot_add_project(my_game game.goose "project.godot;main.tscn")
```

Pass an empty resource list and `PROJECT_DIR path/to/godot_project` to build into a Godot project directly. The helper puts the extension under `addons/my_game/`. Use the staged build above for `HOT_RELOAD` and the generated desktop export presets.

Use one Goose entry point per extension and register its classes and compiled scripts there. Node handles store IDs and resolve them before use. Engine values are scoped to a callback. Retain a value before storing it across callbacks, and release it with its owner. Calls into the engine and Goose game callbacks run on the scene thread.

[The typed engine wrappers](src/goose/engine.goose) are generated from Godot's `extension_api.json`. The build checks that regeneration matches the package. The package also provides conversion for vectors, color, UTF-8 strings, scene paths, Variants, arrays, dictionaries, and packed bytes.

The generator covers compatible signatures on core nodes, controls, cameras, bodies, input, animation, and SceneTree. Use `godot::call` for additional engine instance methods. Native classes and compiled scripts expose enter-tree, ready, process, physics process, draw, input, unhandled-input, and exit-tree callbacks. Read the input event with `godot::argument()`.

Pass a slice of type constants to `define_method` or `define_signal` for up to eight arguments. Read method arguments with `godot::argument(index)` and pass a slice of boxed values to `emit_signal`. Use `define_property` with a boxed default to expose a Boolean, scalar, vector, color, or string in the Inspector. Use `define_resource_property` for a typed resource reference.

## Repository layout

- [`src/goose/`](src/goose) contains the bindings and generated engine wrappers.
- [`src/native/`](src/native) contains the C adapter for Godot's GDExtension ABI.
- [`cmake/`](cmake) contains the project build helper. [`tools/`](tools) contains the Goose binding generator and CI installer.
- [`examples/`](examples) contains playable projects. [`tests/`](tests) contains dedicated test projects and fixtures.

Goose loads [`godot.goose`](godot.goose) and [`godot.build`](godot.build) from the package root. CMake starts at [`CMakeLists.txt`](CMakeLists.txt).

## Editing and reload

Run `cmake --build build --target arena_check` for JSON compiler diagnostics. Rebuild the extension after changing code. Pass `HOT_RELOAD` to the project helper for projects that register native classes. The build stages each revision at a distinct library path. Reload the `.gdextension` with `GDExtensionManager.reload_extension` from an editor script. Godot restores saved properties when the library reloads, and Goose starts with fresh runtime state.

Attachable scripts use build-time compilation. Import the script from your Goose entry point and register its resource path and base class with `define_script`. If you use a staged build, list the script among its resources. With **Goose Build** enabled, the next **Run Project** compiles the script and starts a fresh game with that revision. Reopen the editor to refresh the loaded extension's classes and script metadata.

Rerun setup with `-DGOOSE_DEBUG=ON` for Goose runtime checks, native debug symbols, and Godot debugger support in native-only projects. Projects with attached Goose scripts already have debugger support. Call `godot::debug_break("res://path/to/script.goose", line, "function_name", locals)` from a callback to pause in Godot’s debugger. Pass a Dictionary of string names to values for the Locals view. Use `debug_point` to pause only when a breakpoint is set at that source location. These calls instrument explicit locations in Goose code.

## Mobile exports

Install the Android NDK and Ninja, then rerun the setup command with `-DANDROID_NDK=/path/to/ndk`. Setup adds arm64-v8a and x86-64 libraries alongside the desktop library. Rebuild with the same option after changing Goose code. Configure the Android SDK, JDK, and matching Godot templates, then export from Godot with those architectures selected. Set a project icon and enable ETC2/ASTC texture importing in existing projects.

On macOS, install Xcode and Ninja, then rerun setup with `-DGOOSE_IOS=ON` to build the arm64 iOS library. Configure the iOS export preset in Godot with your Apple team and bundle identifier, then export the Xcode project. Rebuild with the same option before re-exporting Goose changes.

Web exports require a WebAssembly-compatible Goose runtime. [Goose upstream tracks the WebAssembly runtime design](https://github.com/aardappel/goose/blob/master/docs/design/wasm.md).

## Tests

`tests/` contains independent Godot projects and fixtures for the binding. The integration suite covers lifecycle callbacks, typed properties, signal delivery and disconnection, freed handles, resource ownership and serialization, engine calls, interop values, and attachable scripts. CTest also launches the standalone examples.

Run the suite with `mise run test`, including the editor reload fixture. Install the matching Godot export templates and run `mise run test --exports` to include the desktop export checks.

To run the same checks directly with CMake, enable the export and reload fixtures.

```sh
cmake -S . -B build -DGODOT_EXPORT_TEST=ON -DGODOT_RELOAD_TEST=ON
cmake --build build --config Release --parallel
ctest --test-dir build -C Release --output-on-failure
```
