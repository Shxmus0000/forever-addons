"""Run the shared UI integration test and each addon regression suite."""
from pathlib import Path
import subprocess
import sys


tests = Path(__file__).resolve().parent
suites = (
    "run_suite_ui_tests.py",
    "run_craft_orders_tests.py",
    "run_meter_tests.py",
    "run_party_quest_tests.py",
    "run_profession_plans_tests.py",
    "run_tests.py",  # Forever Profit
    "run_set_builder_tests.py",
)

if __name__ == "__main__":
    failed = []
    for suite in suites:
        print(f"Running {suite}", flush=True)
        if subprocess.run([sys.executable, str(tests / suite)]).returncode:
            failed.append(suite)
    if failed:
        sys.exit("Failed suites: " + ", ".join(failed))
