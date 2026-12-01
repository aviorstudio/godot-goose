"""Install Godot export templates and compatibility runtimes for CI."""

import hashlib
import os
from pathlib import Path
import shutil
import sys
import time
import urllib.error
import urllib.request
from zipfile import ZipFile


TEMPLATE_RELEASE = "4.7.2-stable"
TEMPLATES = "f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011"
COMPATIBILITY = {
    "4.7-stable": "0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c",
    "4.8-rc1": "6c388a62dc899d1cf37334fd28733d4277aeea99d71918b9a5810af50cd38eba",
}

PLATFORM_TEMPLATES = {
    "Linux": ("linux_release.x86_64", "android_release.apk"),
    "Windows": ("windows_release_x86_64.exe", "windows_release_x86_64_console.exe"),
    "macOS": ("macos.zip", "ios.zip"),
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


def install_templates(platform):
    temp = Path(os.environ["RUNNER_TEMP"])
    templates = PLATFORM_TEMPLATES[platform]
    template_cache = temp / "godot-export-cache"
    template_cache.mkdir(exist_ok=True)
    if any(not (template_cache / filename).is_file() for filename in templates):
        name = f"Godot_v{TEMPLATE_RELEASE}_export_templates.tpz"
        template_archive = download(temp, "godotengine/godot-builds", TEMPLATE_RELEASE, name, TEMPLATES)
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
    template_dir = data_dir / "export_templates" / TEMPLATE_RELEASE.replace("-", ".")
    template_dir.mkdir(parents=True, exist_ok=True)
    for filename in templates:
        installed = shutil.copyfile(template_cache / filename, template_dir / filename)
        installed.chmod(0o755)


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
        install_templates(sys.argv[1])
