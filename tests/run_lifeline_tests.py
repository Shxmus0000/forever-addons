"""Run Lifeline's shipped frames and event handlers under Lua 5.1."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

folder = root / "ForeverLifeline"
for case in ("lifeline_tests.lua", "lifeline_layout_tests.lua"):
    lua = LuaRuntime(unpack_returned_tuples=True)
    for mock in ("wow_mock.lua", "meter_mock.lua", "lifeline_mock.lua"):
        lua.execute((root / "tests" / mock).read_text("utf-8"), name=mock)
    lua.globals().L = lua.table()
    for entry in (folder / "ForeverLifeline.toc").read_text("utf-8").splitlines():
        if entry.endswith(".lua"):
            lua.execute((folder / entry).read_text("utf-8"), folder.name, lua.globals().L, name=entry)
    lua.execute((root / "tests" / case).read_text("utf-8"), name=case)
