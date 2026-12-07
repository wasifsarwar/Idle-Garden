"""Import once, then run the native suites in independent temporary gardens."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
from pathlib import Path
import subprocess
import tempfile

GAME = Path(__file__).resolve().parents[1] / "game"


def run_godot(arguments, timeout, label):
    command = [os.environ.get("GODOT", "godot"), "--headless", "--path", GAME, *arguments]
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, timeout=timeout)
    # Godot can report a script error and still exit with status zero.
    if result.returncode or "SCRIPT ERROR:" in result.stdout:
        raise RuntimeError(f"{label} failed (exit {result.returncode})\n{result.stdout}")
    return result.stdout


def run_suite(suite, scratch):
    garden = scratch / suite.stem
    garden.mkdir()
    return run_godot(["--log-file", garden / "engine.log", "--script", suite.relative_to(GAME),
                      "--", garden], timeout=120, label=suite.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=min(2, os.cpu_count() or 1),
                        help="maximum simultaneous Godot processes (default: up to two)")
    workers = parser.parse_args().jobs
    if workers < 1:
        parser.error("--jobs must be at least one")
    suites = sorted((GAME / "tests").glob("test_*.gd"))
    if not suites:
        raise SystemExit("No Godot test suites found")
    with tempfile.TemporaryDirectory(prefix="sprout-tests-") as directory:
        scratch = Path(directory)
        print(run_godot(["--log-file", scratch / "import.log", "--import"], 180, "Import"), flush=True)
        with ThreadPoolExecutor(max_workers=min(workers, len(suites))) as pool:
            jobs = {pool.submit(run_suite, suite, scratch): suite for suite in suites}
            for job in as_completed(jobs):
                # Keep each suite's output together even when several finish at once.
                print(f"{jobs[job].name}\n{job.result()}", flush=True)
    print(f"Passed {len(suites)} Godot suites")


if __name__ == "__main__":
    main()
