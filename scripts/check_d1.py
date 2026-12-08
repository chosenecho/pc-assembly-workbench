"""Run the mandatory D1 regressions on Linux: GODOT_BIN=/path/to/godot python3 scripts/check_d1.py."""

import os
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parent.parent
ENGINE = os.environ.get("GODOT_BIN", "godot")
VERSION = "4.7.2.stable.official.ed1daf0bf"
SUITES = {
    "d1_fail_fast_regression": "Fail-fast gameplay regression",
    "d1_cpu_alignment_practice_regression": "D1 CPU alignment regression",
    "d1_practice_route_regression": "D1 five-practice route regression",
}
# The game loads baked assets. Only this exact editor-only message is optional.
BLENDER = "ERROR: Blender path is invalid or not set, check your Editor Settings. Cannot configure blender path in headless mode."


def run(label, args, env, *, marker=None):
    print(f"== {label} ==", flush=True)
    try:
        proc = subprocess.run([ENGINE, "--headless", "--path", ".", *args], cwd=ROOT, env=env,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
    except subprocess.TimeoutExpired as exc:
        print((exc.stdout or b"").decode(errors="replace"), flush=True)
        raise SystemExit(f"{label}: timed out after 180 seconds") from None
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout.decode(errors="replace"))
    print(log, end="", flush=True)
    if proc.returncode:
        raise SystemExit(f"{label}: Godot exited with status {proc.returncode}")
    lines = log.splitlines()
    for line in lines:
        if marker is None and line == BLENDER:
            continue
        if re.match(r"\s*(?:(?:SCRIPT |USER )?ERROR|Parse Error|Compile Error):", line):
            raise SystemExit(f"{label}: {line}")
    if marker:
        summaries = [line for line in lines if line.startswith(marker + ":")]
        if len(summaries) != 1 or not re.fullmatch(rf"{re.escape(marker)}: [1-9]\d* checks, 0 failures", summaries[0]):
            raise SystemExit(f"{label}: did not report one successful completion")


def main():
    for path in ("project.godot", "workbench/main.tscn", "catalog/hardware-samples.json",
                 "assets/precision/b650_tomahawk.scn", "assets/precision/electric_ph2_driver.scn",
                 *(f"tests/integration/{name}.gd" for name in SUITES)):
        if not (ROOT / path).is_file() or not (ROOT / path).stat().st_size:
            raise SystemExit(f"Missing or empty required D1 file: {path}")

    with tempfile.TemporaryDirectory(prefix="godot-d1-") as tmp:
        env = dict(os.environ, XDG_DATA_HOME=f"{tmp}/data", XDG_CACHE_HOME=f"{tmp}/cache",
                   XDG_CONFIG_HOME=f"{tmp}/config")
        env.setdefault("GODOT_BRIDGE_PORT", "19701")
        try:
            version = subprocess.check_output([ENGINE, "--version"], env=env, timeout=15, text=True).strip()
        except (OSError, subprocess.SubprocessError) as exc:
            raise SystemExit(f"Cannot run {ENGINE} --version: {exc}") from None
        if version != VERSION:
            raise SystemExit(f"Required Godot {VERSION}; got {version!r}")
        run("Import project", ["--import"], env)
        for name, marker in SUITES.items():
            run(name, ["--script", f"res://tests/integration/{name}.gd"], env, marker=marker)


if __name__ == "__main__":
    main()
