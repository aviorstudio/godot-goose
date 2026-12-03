"""Exercise the setup entry points against a packaged SDK or the public release."""
import argparse
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess
import tempfile
from threading import Thread
from urllib.request import urlopen


ROOT = Path(__file__).resolve().parents[2]
SITE = "https://aviorstudio.github.io/godot-goose"
WINDOWS = os.name == "nt"


@contextmanager
def serve(assets, version):
    if assets is None:
        yield {}
        return

    class Handler(SimpleHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/releases/latest":
                self.send_response(302)
                self.send_header("Location", f"/releases/tag/{version}")
                self.end_headers()
            elif self.path == f"/releases/tag/{version}":
                self.send_response(200)
                self.end_headers()
            else:
                super().do_GET()

    downloadable = directory / "releases" / "download" / version
    shutil.copytree(assets, downloadable)
    class Handler(SimpleHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/releases/latest":
                self.send_response(302)
                self.send_header("Location", f"/releases/tag/{version}")
                self.end_headers()
                return
            if self.path == f"/releases/tag/{version}":
                self.send_response(200)
                self.end_headers()
                return
            for prefix in ("/releases", "/pinned"):
                download = f"{prefix}/download/{version}/"
                if self.path.startswith(download):
                    self.path = f"/{self.path.removeprefix(download)}"
                    return super().do_GET()
            self.send_error(404)

    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=assets)) as server:
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            yield {"GODOT_GOOSE_RELEASES_URL": f"http://127.0.0.1:{server.server_port}/releases"}
        finally:
            server.shutdown()
            worker.join()


def checked(arguments, **options):
    result = subprocess.run(arguments, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=360, **options)
    output = result.stdout.decode(errors="replace")
    print(output, end="", flush=True)
    result.check_returncode()
    return output


def setup(project, script, environment, *, version=None):
    if WINDOWS:
        command = ["pwsh", "-NoProfile", "-NonInteractive", "-File", str(script)]
        if version:
            command.extend(("-Version", version))
        options = {}
    else:
        command = ["sh", "-s", "--"]
        if version:
            command.extend(("--version", version))
        options = {"input": script.read_bytes()}
    checked(command, cwd=project, env=environment, **options)


def verify_game(project, version):
    assert (project / "godot-goose.version").read_text().strip() == version
    godot = next(
        line.split("=", 1)[1]
        for line in (project / ".godot/goose-build/CMakeCache.txt").read_text().splitlines()
        if line.startswith("GODOT_EXECUTABLE:FILEPATH=")
    )
    checked([godot, "--headless", "--path", str(project), "--import",
             "--log-file", str(project / ".godot/import.log")])
    run = checked([godot, "--headless", "--path", str(project), "--quit-after", "10",
                   "--log-file", str(project / ".godot/run.log")])
    assert "Hello from Goose!" in run and "ERROR:" not in run, "The new extension did not run"


def verify(assets, version):
    with tempfile.TemporaryDirectory(prefix="godot goose verified ") as temp:
        path = Path(temp)
        name = "setup.ps1" if WINDOWS else "setup"
        script = path / name
        source = subprocess.check_output(["git", "show", f"HEAD:docs/{name}"], cwd=ROOT)
        if assets is None:
            with urlopen(f"{SITE}/{name}", timeout=30) as response:
                assert response.read() == source, "The published bootstrap differs from the tested source"
        script.write_bytes(source)
        cache = os.environ.get("GODOT_GOOSE_CACHE_DIR", str(path / "sdk cache"))
        with serve(assets, version) as release:
            env = os.environ | release | {"GODOT_GOOSE_CACHE_DIR": cache}
            fresh = path / "new game"
            fresh.mkdir()
            setup(fresh, script, env)
            verify_game(fresh, version)

            existing = path / "existing game"
            other = existing / "addons/other"
            other.mkdir(parents=True)
            (other / "plugin.cfg").write_text(
                '[plugin]\nname="Other"\nscript="plugin.gd"\n', encoding="utf-8"
            )
            (other / "plugin.gd").write_text("@tool\nextends EditorPlugin\n", encoding="utf-8")
            config = existing / "project.godot"
            scene = existing / "main.tscn"
            config.write_text(
                'config_version=5\n\n[application]\nconfig/name="Existing project"\n'
                'run/main_scene="res://main.tscn"\n\n[editor_plugins]\n'
                'enabled=PackedStringArray("res://addons/other/plugin.cfg")\n\n'
                '[rendering]\nrenderer/rendering_method="gl_compatibility"\n',
                encoding="utf-8",
            )
            scene.write_text(
                '[gd_scene format=3]\n\n[node name="Main" type="GooseGame"]\n', encoding="utf-8"
            )
            original_scene = scene.read_bytes()
            setup(existing, script, env, version=version)
            verify_game(existing, version)
            saved_settings = config.read_text()
            assert 'config/name="Existing project"' in saved_settings
            assert '"res://addons/other/plugin.cfg", "res://addons/goose_game/plugin.cfg"' in saved_settings
            assert scene.read_bytes() == original_scene
            if assets is not None:
                # A pinned teammate setup must bypass latest, even if that endpoint is unavailable.
                pinned = release["GODOT_GOOSE_RELEASES_URL"].removesuffix("/releases") + "/pinned"
                setup(existing, script, env | {"GODOT_GOOSE_RELEASES_URL": pinned})
                assert config.read_text() == saved_settings
                assert scene.read_bytes() == original_scene


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--assets", type=Path)
    mode.add_argument("--production", action="store_true")
    parser.add_argument("--version", required=True)
    cli = parser.parse_args()
    verify(cli.assets, cli.version)
