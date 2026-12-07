"""Import the project and run each Godot suite in its own temporary garden."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

GAME = Path(__file__).resolve().parents[1] / "game"


def run_godot(arguments, timeout):
    command = [os.environ.get("GODOT", "godot"), "--headless", "--path", GAME, *arguments]
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, timeout=timeout)
    print(result.stdout, end="", flush=True)
    # Some Godot script errors leave the process exit status at zero.
    if result.returncode or "SCRIPT ERROR:" in result.stdout:
        raise SystemExit(result.returncode or 1)


def main():
    suites = sorted((GAME / "tests").glob("test_*.gd"))
    if not suites:
        sys.exit("No Godot test suites found")
    with tempfile.TemporaryDirectory(prefix="sprout-tests-") as scratch:
        run_godot(["--log-file", Path(scratch) / "import.log", "--import"], timeout=180)
        for suite in suites:
            print(f"Running {suite.name}", flush=True)
            garden = Path(scratch) / suite.stem
            garden.mkdir()
            run_godot(["--log-file", garden / "engine.log", "--script", suite.relative_to(GAME),
                       "--", garden], timeout=120)
    print(f"Passed {len(suites)} Godot suites")


if __name__ == "__main__":
    main()
