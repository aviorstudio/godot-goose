"""Package the Godot Goose SDK from an exact git revision."""
import argparse
import gzip
import hashlib
import io
from pathlib import Path
import re
import subprocess
import tarfile
import tomllib


ROOT = Path(__file__).resolve().parents[1]
SDK_FILES = (
    "LICENSE", "godot.goose", "godot.build", "src", "cmake",
    "tools/bindgen.goose", "tools/bootstrap.cmake", "tools/setup.cmake", "tools/starter",
)
TOOL_PATHS = {
    "linux-x64": {
        "cmake": "{archive}/bin/cmake",
        "goose": "{archive}/goose",
        "godot": "Godot_v{version}_linux.x86_64",
        "ninja": "ninja",
    },
    "macos-arm64": {
        "cmake": "{archive}/CMake.app/Contents/bin/cmake",
        "goose": "{archive}/goose",
        "godot": "Godot.app/Contents/MacOS/Godot",
        "ninja": "ninja",
    },
    "windows-x64": {
        "cmake": "{archive}/bin/cmake.exe",
        "goose": "{archive}/goose.exe",
        "godot": "Godot_v{version}_win64_console.exe",
        "ninja": "ninja.exe",
    },
}
LOCK_NAMES = {
    "cmake": "cmake",
    "goose": "github:aardappel/goose",
    "godot": "github:godotengine/godot-builds",
    "ninja": "ninja",
}


def git(*arguments):
    return subprocess.check_output(["git", *arguments], cwd=ROOT)


def toolchain(lock, platform):
    rows = []
    for name, executable_template in TOOL_PATHS[platform].items():
        entries = lock["tools"][LOCK_NAMES[name]]
        platform_key = f"platforms.{platform}"
        entry, = [entry for entry in entries if platform_key in entry]
        locked = entry[platform_key]
        url = locked["url"]
        if not (url.startswith("https://github.com/") and
                re.fullmatch(r"sha256:[a-f0-9]{64}", locked["checksum"])):
            raise ValueError(f"Missing pinned download for {name} on {platform}")
        stem = url.rsplit("/", 1)[1].removesuffix(".tar.gz").removesuffix(".zip")
        executable = executable_template.format(archive=stem, version=entry["version"])
        rows.append("|".join((name, locked["checksum"].removeprefix("sha256:"), url, executable)))
    return ("\n".join(rows) + "\n").encode()


def package(source, version, output):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("Use a release version such as v0.0.1")
    lock = tomllib.loads(git("show", f"{source}:mise.lock").decode())
    source_archive = git("archive", "--format=tar", source, "--", *SDK_FILES)
    output.mkdir(parents=True, exist_ok=True)
    asset = output / f"godot-goose-{version}.tar.gz"
    with tarfile.open(fileobj=io.BytesIO(source_archive)) as source_tar:
        with asset.open("wb") as raw, gzip.GzipFile(filename="", mode="wb", fileobj=raw, mtime=0) as zipped:
            with tarfile.open(fileobj=zipped, mode="w") as release_tar:
                for entry in source_tar:
                    release_tar.addfile(entry, source_tar.extractfile(entry) if entry.isfile() else None)
                for platform in TOOL_PATHS:
                    content = toolchain(lock, platform)
                    entry = tarfile.TarInfo(f"toolchains/{platform}.txt")
                    entry.size = len(content)
                    release_tar.addfile(entry, io.BytesIO(content))
    digest = hashlib.sha256(asset.read_bytes()).hexdigest()
    (output / "checksums.txt").write_text(f"{digest}  {asset.name}\n", encoding="ascii", newline="\n")
    print(asset)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    package(args.source, args.version, args.output)
