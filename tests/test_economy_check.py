import os
import pathlib
import subprocess

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS = ("rojo", "lune", "selene", "stylua", "luau-lsp")


def run_economy(tmp_path, lune_exit=0):
    """luau-check.sh economy with stub tools on PATH (so nothing is downloaded); returns (result, logged calls)."""
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    log = tmp_path / "calls.txt"
    for tool in TOOLS:
        exit_code = lune_exit if tool == "lune" else 0
        stub = bin_dir / tool
        stub.write_text(f'#!/bin/sh\necho "{tool} $*" >> "{log}"\nexit {exit_code}\n', encoding="utf-8")
        stub.chmod(0o755)
    env = dict(os.environ, PATH=f"{bin_dir}{os.pathsep}{os.environ['PATH']}")
    done = subprocess.run(
        ["bash", "scripts/ci/luau-check.sh", "economy"], cwd=ROOT, env=env, capture_output=True, text=True, check=False
    )
    calls = log.read_text(encoding="utf-8").splitlines() if log.exists() else []
    return done, calls


def test_economy_mode_runs_only_the_economy_script_with_lune(tmp_path):
    done, calls = run_economy(tmp_path)
    assert done.returncode == 0, done.stderr
    assert calls == ["lune run scripts/economy"]


def test_economy_mode_fails_when_the_economy_script_fails(tmp_path):
    done, calls = run_economy(tmp_path, lune_exit=1)
    assert done.returncode == 1
    assert calls == ["lune run scripts/economy"]


def test_project_check_runs_the_economy_through_luau_check():
    text = (ROOT / "project.mk").read_text(encoding="utf-8")
    assert "bash scripts/ci/luau-check.sh economy" in text
    assert "lune run scripts/economy" not in text
