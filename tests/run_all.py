"""Run the shared UI integration test and each addon regression suite."""
from pathlib import Path
import subprocess
import sys


tests = Path(__file__).resolve().parent
shared_ui = tests / "run_suite_ui_tests.py"

if __name__ == "__main__":
    failed = []
    addon_suites = sorted(path for path in tests.glob("run*_tests.py") if path != shared_ui)
    for suite in [shared_ui, *addon_suites]:
        print(f"Running {suite.name}", flush=True)
        if subprocess.run([sys.executable, str(suite)]).returncode:
            failed.append(suite.name)
    if failed:
        sys.exit("Failed suites: " + ", ".join(failed))
