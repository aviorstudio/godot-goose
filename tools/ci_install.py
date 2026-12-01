"""Install the pinned compilers and the desktop export template for CI."""

import hashlib
import os
from pathlib import Path
import shutil
import sys
import tarfile
import time
import urllib.error
import urllib.request
from zipfile import ZipFile


GOOSE = "v2026.4"
GODOT = "4.7.2-stable"
TEMPLATES = "f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011"
COMPATIBILITY = {
    "4.7-stable": "0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c",
    "4.8-rc1": "6c388a62dc899d1cf37334fd28733d4277aeea99d71918b9a5810af50cd38eba",
}

PLATFORMS = {
    "Linux": (
        "linux-x64.tar.gz", "559ad7572df89fcd1273512d8679528bcdf876c252ec1f31608d3808b24125b3",
        "linux.x86_64.zip", "cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4",
        ("linux_release.x86_64", "android_release.apk"),
    ),
    "Windows": (
        "windows-x64.zip", "87ceb0ff2394e0ac4154b6c6b865c084cadbf236558cc956b114f37d6e619cdb",
        "win64.exe.zip", "731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953",
        ("windows_release_x86_64.exe", "windows_release_x86_64_console.exe"),
    ),
    "macOS": (
        "macos-arm64.tar.gz", "8ef0b5a864a719bd095b8376bed069d0edc77a0ce8f3cb9d59fdf87291a3a922",
        "macos.universal.zip", "c58a24e31d720be9d62f60cb5627c4e695fb72f21b0cfe1bc9ccaa9a3b3ba63e",
        ("macos.zip", "ios.zip"),
    ),
}


def download(directory, repository, version, name, digest):
    destination = directory / name
    url = f"https://github.com/{repository}/releases/download/{version}/{name}"
    for attempt in range(3):
        try:
            with urllib.request.urlopen(url, timeout=120) as response, destination.open("wb") as file:
                shutil.copyfileobj(response, file)
            break
        except urllib.error.HTTPError as error:
            if error.code < 500 or attempt == 2:
                raise
            time.sleep(2 ** attempt)
    with destination.open("rb") as file:
        hasher = hashlib.sha256()
        for block in iter(lambda: file.read(1024 * 1024), b""):
            hasher.update(block)
        if hasher.hexdigest() != digest:
            raise RuntimeError(f"Unexpected checksum for {name}")
    return destination


def install(platform):
    temp = Path(os.environ["RUNNER_TEMP"])
    path_file = Path(os.environ["GITHUB_PATH"])
    goose_suffix, goose_hash, godot_suffix, godot_hash, templates = PLATFORMS[platform]
    goose_archive = download(temp, "aardappel/goose", GOOSE, f"goose-{GOOSE}-{goose_suffix}", goose_hash)
    goose_dir = temp / goose_archive.name.removesuffix(".tar.gz").removesuffix(".zip")
    if goose_suffix.endswith(".zip"):
        with ZipFile(goose_archive) as archive:
            archive.extractall(temp)
    else:
        with tarfile.open(goose_archive) as archive:
            archive.extractall(temp, filter="data")
    goose_binary = next(goose_dir.rglob("goose.exe" if platform == "Windows" else "goose"))

    name = f"Godot_v{GODOT}_{godot_suffix}"
    godot_archive = download(temp, "godotengine/godot-builds", GODOT, name, godot_hash)
    godot_dir = temp / "godot-bin"
    with ZipFile(godot_archive) as archive:
        archive.extractall(godot_dir)
    if platform == "macOS":
        godot_binary = godot_dir / "Godot.app" / "Contents" / "MacOS" / "Godot"
    elif platform == "Windows":
        godot_binary = godot_dir / "godot.exe"
        (godot_dir / name.removesuffix(".zip")).rename(godot_binary)
        wrapper = next(godot_dir.glob("*_console.exe"))
        wrapper.rename(godot_dir / "godot_console.exe")
    else:
        godot_binary = godot_dir / "godot"
        (godot_dir / name.removesuffix(".zip")).rename(godot_binary)
    godot_binary.chmod(0o755)
    goose_binary.chmod(0o755)

    template_cache = temp / "godot-export-cache"
    template_cache.mkdir(exist_ok=True)
    if any(not (template_cache / filename).is_file() for filename in templates):
        template_archive = download(
            temp, "godotengine/godot-builds", GODOT,
            f"Godot_v{GODOT}_export_templates.tpz", TEMPLATES,
        )
        with ZipFile(template_archive) as archive:
            for filename in templates:
                with archive.open(f"templates/{filename}") as source:
                    with (template_cache / filename).open("wb") as destination:
                        shutil.copyfileobj(source, destination)
        template_archive.unlink()

    if platform == "Windows":
        data_dir = Path(os.environ["APPDATA"]) / "Godot"
    elif platform == "macOS":
        data_dir = Path.home() / "Library" / "Application Support" / "Godot"
    else:
        data_dir = Path.home() / ".local" / "share" / "godot"
    template_dir = data_dir / "export_templates" / "4.7.2.stable"
    template_dir.mkdir(parents=True, exist_ok=True)
    for filename in templates:
        installed = shutil.copyfile(template_cache / filename, template_dir / filename)
        installed.chmod(0o755)

    with path_file.open("a", encoding="utf-8") as file:
        file.write(f"{goose_binary.parent}\n{godot_binary.parent}\n")


def install_compatibility_engines():
    directory = Path(os.environ["RUNNER_TEMP"]) / "compat-godot"
    directory.mkdir()
    for version, digest in COMPATIBILITY.items():
        name = f"Godot_v{version}_linux.x86_64"
        archive = download(directory, "godotengine/godot-builds", version, f"{name}.zip", digest)
        with ZipFile(archive) as godot:
            godot.extract(name, directory)
        (directory / name).chmod(0o755)
        archive.unlink()


if __name__ == "__main__":
    if sys.argv[1] == "compatibility":
        install_compatibility_engines()
    else:
        install(sys.argv[1])
