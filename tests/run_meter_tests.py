"""Load the shipped TOC and exercise the meter against the project's WoW UI mock."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

folder = ROOT / "addons/ForeverMeter"
tests = ROOT / "addons/tests"
chunks = [
    (folder / name).read_text(encoding="utf-8")
    for name in (folder / "ForeverMeter.toc").read_text().splitlines() if name.endswith(".lua")
]
for suite in ["meter_tests.lua", "meter_recap_tests.lua", "meter_edit_mode_tests.lua"]:
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute((tests / "wow_mock.lua").read_text(encoding="utf-8"))
    lua.globals().load_meter = lua.eval("function(chunks) local ns = {}; for _, f in ipairs(chunks) "
                                       "do assert(loadstring(f))('ForeverMeter', ns) end; return ns end")
    lua.globals().meter_chunks = lua.table_from(chunks)
    lua.execute((tests / "meter_mock.lua").read_text(encoding="utf-8") + (tests / suite).read_text(encoding="utf-8"))
