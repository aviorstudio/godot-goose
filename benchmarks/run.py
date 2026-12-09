#!/usr/bin/env python3
"""Benchmark orchestrator (development only). See benchmarks/README.md.

  run.py stage <impl> <library>     stage a Godot project for an implementation
  run.py once <impl> [driver args]  run one stage once and print the RESULT lines
  run.py bench [--rounds N]        build everything, run the suite, write results/<date>-<release>.json
  run.py suite [--rounds N] ...     interleaved rounds over all staged implementations, medians
"""
import argparse, hashlib, json, os, shutil, statistics, subprocess, sys, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
STAGES = Path(os.environ.get("BENCH_STAGES", HERE.parent / "build" / "bench-stages"))
CPUS = os.environ.get("BENCH_CPUS", "13-15")
GODOT = os.environ.get("GODOT", "godot")
IMPLS = ["Goose", "Rust", "Cpp", "Gd", "None"]


def pinned(cmd):
    return ["taskset", "-c", CPUS] + cmd if CPUS != "none" else cmd


def kind(impl):
    return impl.split("@")[0]  # "Goose@before" stages another build of the Goose implementation


def stage(impl, library):
    out = STAGES / impl
    name = impl
    impl = kind(impl)
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    for f in (HERE / "driver").iterdir():
        shutil.copy(f, out / f.name)
    if impl == "Gd":
        shutil.copytree(HERE / "reference" / "gdscript", out / "gd")
    elif impl != "None":
        lib = Path(library).resolve()
        shutil.copy(lib, out / lib.name)
        (out / "bench.gdextension").write_text(
            '[configuration]\nentry_symbol = "%s"\ncompatibility_minimum = "4.7"\n\n[libraries]\n'
            'linux.x86_64.single = "res://%s"\n' % (os.environ.get("BENCH_ENTRY_" + impl.upper(), {
                "Goose": "goose_project_init", "Rust": "gdext_rust_entry", "Cpp": "cpp_bench_init"}[impl]), lib.name))
        (out / ".godot").mkdir()
        (out / ".godot" / "extension_list.cfg").write_text("res://bench.gdextension\n")
    subprocess.run(pinned([GODOT, "--headless", "--path", str(out), "--import", "--quit"]),
                   check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120)
    print("staged", out)


def once(impl, extra=(), timeout=600):
    cmd = pinned([GODOT, "--headless", "--fixed-fps", "60", "--path", str(STAGES / impl), "--",
                  "impl=" + kind(impl), *extra])
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    res = {}
    for line in r.stdout.splitlines():
        if line.startswith("RESULT\t"):
            _, _, metric, value = line.split("\t")
            res[metric] = float(value)
    if not res:
        sys.stderr.write(r.stdout[-2000:] + r.stderr[-2000:])
    return res


ROOT = HERE.parent
CACHE = Path(os.environ.get("BENCH_CACHE", Path.home() / ".cache" / "godot-goose-bench"))
GODOT_CPP_COMMIT = "8f5fd84de8d5f533c5f72bb438e9e5cb8b029137"


def sh(cmd, **kw):
    print("+", " ".join(map(str, cmd)), flush=True)
    return subprocess.run(pinned([str(c) for c in cmd]), check=True, **kw)


def out(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True).stdout.strip().splitlines()[0]
    except Exception:
        return "unavailable"


def baseline_flags():
    """Every implementation is built for the x86-64 baseline: no -march=native, no AVX-512. Zig's cc
    defaults to the host CPU, so it is given an explicit target; other compilers get -march=x86-64."""
    # Zig's cc defaults to the host CPU, and for Zig an explicit target is the baseline equivalent of
    # -march=x86-64 -mtune=generic, which it does not accept.
    zig = "zig" in subprocess.run(["cc", "--version"], capture_output=True, text=True).stdout.lower()
    return ["-target", "x86_64-linux-gnu"] if zig else ["-march=x86-64", "-mtune=generic"]


RUST_FLAGS = ""  # the default Rust target: x86-64, no target-cpu


def probe(flags):
    """The vector extensions a compiler enables with these flags, for the results file."""
    try:
        text = subprocess.run(["cc", *flags, "-E", "-dM", "-x", "c", "/dev/null"], capture_output=True, text=True).stdout
    except OSError:
        return "unknown"
    return ",".join(f for f in ("SSE4_2", "AVX", "AVX2", "AVX512F") if "__%s__" % f in text) or "baseline"


def build_goose():
    sh(["cmake", "-S", ROOT, "-B", ROOT / "build" / "bench", "-G", "Ninja", "-DCMAKE_BUILD_TYPE=Release", "-DGODOT_BENCH=ON",
        "-DCMAKE_C_FLAGS=" + " ".join(baseline_flags())])
    sh(["cmake", "--build", ROOT / "build" / "bench", "--target", "bench"])
    return ROOT / "build" / "bench" / "bench" / "bin" / "libbench.so"


def build_rust():
    env = dict(os.environ, CARGO_TARGET_DIR=str(CACHE / "rust-target"), RUSTFLAGS=RUST_FLAGS)
    sh(["cargo", "build", "--release", "--locked", "--manifest-path", HERE / "reference" / "rust" / "Cargo.toml"], env=env)
    return CACHE / "rust-target" / "release" / "librust_bench.so"


def build_cpp():
    cpp = CACHE / "godot-cpp"
    if not cpp.exists():
        subprocess.run(["git", "clone", "https://github.com/godotengine/godot-cpp", str(cpp)], check=True)
    subprocess.run(["git", "-C", str(cpp), "checkout", "-q", GODOT_CPP_COMMIT], check=True)
    dump = CACHE / "dump"
    dump.mkdir(parents=True, exist_ok=True)
    if not (dump / "extension_api.json").exists():
        sh([GODOT, "--headless", "--dump-extension-api"], cwd=dump)
    build = CACHE / ("cpp-build-" + hashlib.sha1(str(HERE).encode()).hexdigest()[:8])  # CMake caches the source path
    sh(["cmake", "-S", HERE / "reference" / "cpp", "-B", build, "-G", "Ninja", "-DCMAKE_BUILD_TYPE=Release",
        "-DGODOT_CPP_DIR=" + str(cpp), "-DGODOT_API_DIR=" + str(dump),
        "-DCMAKE_CXX_FLAGS=" + " ".join(baseline_flags()), *os.environ.get("BENCH_CPP_CMAKE_ARGS", "").split()])
    sh(["cmake", "--build", build])
    return next(build.glob("libcppbench*.so"))


def bench(a):
    libs = {"Goose": build_goose, "Rust": build_rust, "Cpp": build_cpp}
    for impl in a.impls.split(","):
        if impl in libs:
            try:
                stage(impl, libs[impl]())
            except Exception as error:  # a missing reference toolchain only skips that reference
                print("skipping", impl, error, file=sys.stderr)
        elif impl == "Gd":
            stage("Gd", None)
    stage("None", None)
    args = ["suite", "--rounds", str(a.rounds), "--impls", a.impls]
    if a.only:
        args += ["--only", a.only]
    meta = {
        "date": time.strftime("%Y-%m-%d"), "release": a.release,
        "commit": out(["git", "-C", str(ROOT), "rev-parse", "HEAD"]),
        "cpu": next((l.split(":")[1].strip() for l in open("/proc/cpuinfo") if l.startswith("model name")), "?"),
        "kernel": out(["uname", "-sr"]), "os": out(["sh", "-c", ". /etc/os-release; echo $PRETTY_NAME"]),
        "pinning": "taskset -c " + CPUS, "godot": out([GODOT, "--version"]), "goose": out(["goose", "--version"]),
        "cc": out(["cc", "--version"]),
        "target_flags": {"godot-goose": "cc " + " ".join(baseline_flags()) + " (vector extensions: " + probe(baseline_flags()) + ")",
                         "gdext": "rustc default target x86_64-unknown-linux-gnu, no target-cpu, RUSTFLAGS empty",
                         "godot-cpp": "c++ " + " ".join(baseline_flags()) + " (vector extensions: " + probe(baseline_flags()) + ")",},
        "references": {"gdext": "godot 0.5.6 (api-4-7, lto fat)", "godot-cpp": "master " + GODOT_CPP_COMMIT[:7] +
                       " (template_release)", "gdscript": "Godot " + out([GODOT, "--version"])},
    }
    results = HERE / "results" / ("%s-%s.json" % (meta["date"], a.release))
    sys.argv = [sys.argv[0], "suite", "--rounds", str(a.rounds), "--impls", a.impls, "--json", str(results),
                "--meta", json.dumps(meta)] + (["--only", a.only] if a.only else [])
    main()


LABELS = {
    "micro.get_position": "get_position (extension to engine)", "micro.set_position": "set_position",
    "micro.many_args": "four-argument call", "micro.static_call": "singleton call (Input)",
    "micro.conv_int": "int round trip", "micro.conv_float": "float round trip", "micro.conv_bool": "bool round trip",
    "micro.conv_vec2": "Vector2 round trip", "micro.conv_vec3": "Vector3 round trip",
    "micro.conv_string": "String round trip", "micro.conv_stringname": "StringName round trip",
    "micro.array_build3": "build an Array of 3", "micro.dict_set_get": "build a Dictionary, 2 sets, 1 get",
    "micro.pba_build": "build a 16-byte PackedByteArray", "micro.create_node": "create and free a Node",
    "micro.create_ref": "create a RefCounted", "micro.signal_emit": "emit a signal with one listener",
    "micro.signal_emit_idle": "emit a signal with no listener", "micro.signal_connect": "connect and disconnect",
    "micro.prop_get": "property get through the class database", "micro.prop_set": "property set through the class database",
    "calls.ping": "engine to extension: int method", "calls.sum3": "engine to extension: three floats",
    "calls.echo_vec2": "engine to extension: Vector2 echo", "calls.echo_string": "engine to extension: String echo",
    "calls.prop_set": "engine to extension: registered property set", "calls.prop_get": "engine to extension: registered property get",
    "create.ref": "engine creates an extension RefCounted", "create.node": "engine creates and frees an extension Node",
    "frames.Tick.1000.ns_per_node": "_process callback, 1,000 nodes", "frames.Tick.10000.ns_per_node": "_process callback, 10,000 nodes",
    "frames.PhysTick.1000.ns_per_node": "_physics_process callback, 1,000 nodes",
    "frames.PhysTick.10000.ns_per_node": "_physics_process callback, 10,000 nodes",
    "startup_ms": "startup to first frame, ms", "mem_bytes_per_object.Light": "memory per bound Node2D (bytes)",
    "mem_bytes_per_object.Ref": "memory per bound RefCounted (bytes)",
}
COLUMNS = [("Goose", "godot-goose"), ("Rust", "gdext"), ("Cpp", "godot-cpp"), ("Gd", "GDScript")]


def verdict(row, only=None):
    g = row.get("Goose")
    names = [only] if only else ["Rust", "Cpp", "Gd"]
    refs = [row[k]["median"] for k in names if k in row and row[k]["median"] > 0]
    if not g or g["median"] < 0:
        return "not available", "n/a"
    if not refs:
        return "-", ""
    best = min(refs)
    ratio = g["median"] / best if best else 1
    spread = max(g["max"] - g["min"], 0) / g["median"] if g["median"] else 0
    if ratio < 0.9 and spread < 0.5:
        return "ahead", "ahead"
    if ratio <= 1.15:
        return "at parity", "parity"
    return "behind", "behind"


def page(results_path):
    from html import escape
    data = json.loads(Path(results_path).read_text())
    meta, med = data["meta"], data["medians"]
    rows = []
    for key, label in LABELS.items():
        row = med.get(key)
        if not row:
            continue
        cells = ""
        for impl, _ in COLUMNS:
            d = row.get(impl)
            cells += "<td>%s</td>" % ("-" if not d else "n/a" if d["median"] < 0 else "%.1f" % d["median"] if d["median"] < 1000 else "%.0f" % d["median"])
        for name in (None, "Rust", "Cpp", "Gd"):
            text, cls = verdict(row, name)
            cells += "<td class=\"%s\">%s</td>" % (cls, text)
        rows.append("<tr><th scope=\"row\">%s</th>%s</tr>" % (escape(label), cells))
    head = "".join("<th>%s</th>" % n for _, n in COLUMNS)
    flags = meta.get("target_flags", {})
    extra = "<section>\n  <h2 id=\"flags\">Build flags and notes</h2>\n  <p>Every implementation is built for the generic x86-64 CPU, with no native tuning. The engine binary is the same for all of them. " + escape("; ".join("%s: %s" % kv for kv in flags.items())) + ".</p>\n"
    extra += "".join("  <p>%s</p>\n" % escape(n) for n in meta.get("notes", [])) + "</section>\n"
    refs = meta.get("references", {})
    return """<section>
  <h2 id="method">Method</h2>
  <p>Measured %s on %s, release %s (commit <code>%s</code>), with %s. Every process, including Godot, was pinned with <code>%s</code>. Godot ran headless with <code>--fixed-fps 60</code>. Each number is the median of %d interleaved rounds, so no implementation always runs first. The spread of each metric is in the results file.</p>
  <p>References: gdext %s; godot-cpp %s; GDScript on the same engine. Each implements the same classes and operations; the contract is in <code>benchmarks/driver/driver.gd</code>. Numbers are nanoseconds per operation unless the row says otherwise. Lower is better. A row is <em>ahead</em> when godot-goose is more than 10 percent faster than the best reference, <em>at parity</em> within 15 percent of it, and <em>behind</em> otherwise. C# was not measured: it needs the .NET build of Godot.</p>
</section>
<section>
  <h2 id="results">Results</h2>
  <table class="benchmarks"><thead><tr><th>Benchmark</th>%s<th>against the best</th><th>against gdext</th><th>against godot-cpp</th><th>against GDScript</th></tr></thead><tbody>
%s
  </tbody></table>
</section>
%s<section>
  <h2 id="rerun">Run it again</h2>
  <p>From a checkout of the bindings repository, with the pinned toolchain installed, run the benchmarks. They are never part of <code>mise run test</code>.</p>
  <div class="listing"><div class="listing-bar"><strong><span class="terminal-icon" aria-hidden="true"></span>Terminal</strong><button type="button" class="copy" data-copy aria-label="Copy command" title="Copy" hidden></button></div><pre tabindex="0"><code>mise run bench -- --rounds 7 --release v0.0.0</code></pre></div>
  <p>This builds the Goose harness, builds the references into <code>~/.cache/godot-goose-bench</code> and stages one Godot project per implementation. It runs interleaved rounds with every process pinned by <code>taskset -c 13-15</code>. A missing reference toolchain only skips that reference. The references need <code>cargo</code> (versions locked by <code>benchmarks/reference/rust/Cargo.lock</code>) and a C++ compiler with CMake for godot-cpp (pinned in <code>benchmarks/reference/cpp/PIN</code>); they are never part of the product.</p>
  <p>Environment variables: <code>BENCH_CACHE</code> moves the cache, <code>BENCH_CPUS</code> changes the pinning (<code>none</code> disables it), <code>BENCH_CPP_CMAKE_ARGS</code> passes compiler options to the godot-cpp build, and <code>GODOT</code> names the Godot binary. Options after <code>--</code> are <code>--rounds N</code>, <code>--impls Goose,Rust,Cpp,Gd</code>, <code>--only micro,calls,frames,create</code> and <code>--release TAG</code>.</p>
  <p>Each run writes <code>benchmarks/results/&lt;date&gt;-&lt;release&gt;.json</code> with the machine, OS, kernel, Godot, Goose and compiler versions, reference versions, commit, pinning, every raw sample, and the median, minimum and maximum of each metric. <code>python3 benchmarks/run.py page FILE</code> prints this page for a results file; <code>run.py stage IMPL LIBRARY</code> and <code>run.py once IMPL</code> stage and run a single implementation, and an implementation named <code>Goose@label</code> stages another build of the Goose harness for A/B runs.</p>
</section>
""" % (meta["date"], escape(meta["cpu"]), escape(meta["release"]), meta["commit"][:7], escape(meta["kernel"] + ", Godot " + meta["godot"]),
       escape(meta["pinning"]), data["rounds"], escape(refs.get("gdext", "")), escape(refs.get("godot-cpp", "")), head, "\n".join(rows), extra)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("stage"); s.add_argument("impl"); s.add_argument("library", nargs="?")
    o = sub.add_parser("once"); o.add_argument("impl"); o.add_argument("extra", nargs="*")
    u = sub.add_parser("suite")
    u.add_argument("--rounds", type=int, default=5)
    u.add_argument("--impls", default="Goose,Rust,Cpp,Gd")
    u.add_argument("--only", default="")
    u.add_argument("--json", default="")
    u.add_argument("--no-memory", action="store_true")
    u.add_argument("--meta", default="{}")
    p = sub.add_parser("page", help="print the docs-site Benchmarks page for a results file")
    p.add_argument("results")
    b = sub.add_parser("bench", help="build every implementation, stage it and run the suite")
    b.add_argument("--rounds", type=int, default=7)
    b.add_argument("--impls", default="Goose,Rust,Cpp,Gd")
    b.add_argument("--only", default="")
    b.add_argument("--release", default="dev")
    a = ap.parse_args()
    if a.cmd == "page":
        print(page(a.results))
        return
    if a.cmd == "bench":
        return bench(a)
    if a.cmd == "stage":
        stage(a.impl, a.library)
    elif a.cmd == "once":
        for k, v in once(a.impl, a.extra).items():
            print(f"{k}\t{v}")
    else:
        impls = [i for i in a.impls.split(",") if (STAGES / i).exists()]
        samples = {}
        extra = ["only=" + a.only] if a.only else []
        def add(impl, res):
            for k, v in res.items():
                samples.setdefault((k, impl), []).append(v)
        for r in range(a.rounds):
            order = impls[r % len(impls):] + impls[:r % len(impls)]
            for impl in order:  # rotate the start so no implementation is always first
                add(impl, once(impl, extra))
            if not a.no_memory:
                for impl in order:
                    for kind in ("Light", "Ref"):
                        add(impl, once(impl, ["mem=" + kind]))
                for engine in ("Node2D", "RefCounted"):
                    add(impl, once(impl, ["mem=@" + engine]))
        table = {}
        for (k, impl), v in sorted(samples.items()):
            table.setdefault(k, {})[impl] = {"median": statistics.median(v), "min": min(v), "max": max(v), "n": len(v)}
        if a.json:
            Path(a.json).parent.mkdir(parents=True, exist_ok=True)
            Path(a.json).write_text(json.dumps({"meta": json.loads(a.meta), "rounds": a.rounds,
                                                "raw": {"%s|%s" % k: v for k, v in samples.items()},
                                                "medians": table}, indent=1))
        names = sorted(table)
        print("%-34s" % "metric" + "".join("%22s" % i for i in impls))
        for k in names:
            row = "%-34s" % k
            for i in impls:
                d = table[k].get(i)
                row += "%22s" % ("-" if not d else ("n/a" if d["median"] < 0 else "%.1f [%.1f-%.1f]" % (d["median"], d["min"], d["max"])))
            print(row)


if __name__ == "__main__":
    main()
