# Benchmarks

Compares godot-goose with gdext (godot-rust), godot-cpp and GDScript on the same Godot build, headless. Every implementation provides the same classes and operations. The contract is the header comment of `driver/driver.gd`; `bench.goose` is the Goose implementation and `reference/` holds the others. The references are development-only and never part of the product build.

## Run

```sh
mise run bench -- --rounds 7 --release v0.0.0
```

This builds the Goose harness, builds the references into `~/.cache/godot-goose-bench` (override with `BENCH_CACHE`), stages one Godot project per implementation, and runs interleaved rounds. Processes are pinned with `taskset -c 13-15` (`BENCH_CPUS` changes it, `none` disables it). A missing reference toolchain only skips that reference. Benchmarks never run in `mise run test`.

Reference toolchains: Rust (`cargo`, versions locked by `reference/rust/Cargo.lock`) and a C++ compiler with CMake for godot-cpp, pinned in `reference/cpp/PIN` and `run.py`. Set `BENCH_CPP_CMAKE_ARGS` to pass compiler options to the godot-cpp build.

## Output

`results/<date>-<release>.json` records the machine, OS, kernel, Godot, Goose and compiler versions, reference versions, commit, pinning, every raw sample, and the median, minimum and maximum of each metric. `python3 benchmarks/run.py page results/<file>.json` prints the docs-site Benchmarks page for a results file.

Other commands: `run.py stage <impl> <library>` stages one library, `run.py once <impl> [only=micro,calls,frames,create]` runs one process, and an implementation named `Goose@label` stages another build of the Goose harness for A/B runs.
