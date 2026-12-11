"""Exercise completed-match capture and the shipped dashboard under Lua 5.1."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

folder = root / "ForeverBattlegroundStats"
for test in ("battleground_stats_tests.lua", "battleground_companions_tests.lua", "battleground_queue_tests.lua"):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute((root / "tests/wow_mock.lua").read_text("utf-8"))
    lua.globals().S = lua.table()
    for entry in (folder / (folder.name + ".toc")).read_text().splitlines():
        if entry.endswith(".lua"):
            lua.execute((folder / entry).read_text("utf-8"), folder.name, lua.globals().S, name=entry)
    lua.execute((root / "tests" / test).read_text("utf-8"), name=test)
