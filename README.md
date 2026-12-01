# godot-goose

Native Godot 4 bindings for [Goose](https://github.com/aardappel/goose). The first example registers a `GooseMover` node with a `speed` Inspector property and an `advanced` signal. Its Goose code moves two nodes independently through the typed `Node2D` bridge.

## Build and run

Use Goose `v2026.4`, the official single-precision Godot `4.7.2`, CMake 3.22 or later, and a C compiler on Linux x86-64. Put `goose` and `godot` on your PATH, or pass their absolute paths as `GOOSE_EXECUTABLE` and `GODOT_EXECUTABLE` when configuring.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel
ctest --test-dir build --output-on-failure
godot --path build/mover
```

Open `build/mover/project.godot` in the Godot editor to inspect the two movers. Make source edits in `examples/mover` and rebuild to copy them into the built project.

To test a desktop export, install the matching Godot Linux release export template and reconfigure.

```sh
cmake -S . -B build -DGODOT_EXPORT_TEST=ON
ctest --test-dir build --output-on-failure
```

Use the `Linux` preset in the editor to export the playable demo. The `Linux Smoke` preset starts the integration checks directly in the exported game.

## Goose API

`godot.goose` defines the `Node2D` handle. `node2d.goose` exposes `godot::is_valid` and `godot::translate`. The bridge resolves the Godot instance ID on each call and returns false for a freed ID or an object of the wrong type. Use the bindings on the scene thread.

`examples/mover/mover.goose` shows how to import the package and export callbacks. CMake compiles that file and the binding to C and links them with the native adapter into one GDExtension. The example runs from compiled code and can be used alongside ordinary Godot nodes. Its smoke tests cover scene loading, per-node state, property values, synchronous signal delivery, rejection of nested Goose calls, and handle invalidation.
