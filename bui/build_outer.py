#!/usr/bin/env python3
import os, pathlib, shutil, subprocess, sys

root = pathlib.Path(__file__).resolve().parents[1]
bui_root = pathlib.Path(os.environ.get("BUI_ROOT", root.parent.parent / "spike/moonbit-bui/vendor/BUI")).resolve()
moon_home = pathlib.Path(os.environ.get("MOON_HOME", pathlib.Path.home() / ".moon")).resolve()
profile = os.environ.get("WEI_PROFILE", "debug")
out = root / "_build" / "bui-host"

if not bui_root.exists():
    sys.exit(f"BUI_ROOT does not exist: {bui_root}")

# moon still tries its own executable link at the end. That link is intentionally
# not authoritative here; the objects and stub archives produced before it are
# the input to the platform-aware CMake link below.
moon = None
for _ in range(4):
    moon = subprocess.run(["moon", "build", "bui", "--target", "native"], cwd=root)
build_bui = root / "_build/native" / profile / "build/bui"
found = sorted(build_bui.rglob("bui.o")) + sorted(build_bui.rglob("bui.obj"))
if not found:
    sys.exit(f"MoonBit did not produce bui.o/bui.obj under {build_bui} (moon exit {moon.returncode})")

cmake_bin = shutil.which("cmake") or str(root.parent.parent / "spike/moonbit-bui/.venv/lib/python3.9/site-packages/cmake/data/bin/cmake")

configure = [
    cmake_bin, "-S", str(root / "bui/host"), "-B", str(out),
    f"-DWEI_ROOT={root}", f"-DBUI_ROOT={bui_root}", f"-DMOON_HOME={moon_home}",
    f"-DPROFILE={profile}", "-DCMAKE_BUILD_TYPE=Release",
]
if os.name == "nt":
    configure += ["-T", "ClangCL"]
subprocess.run(configure, check=True)
subprocess.run([cmake_bin, "--build", str(out), "--config", "Release", "--parallel"], check=True)
print(out / ("Release/wei-bui.exe" if os.name == "nt" else "wei-bui"))
