"""Exercise completed-match capture and the shipped dashboard under Lua 5.1."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute((root / "tests/wow_mock.lua").read_text("utf-8"))
folder = root / "ForeverBattlegroundStats"
lua.globals().S = lua.table()
for entry in (folder / (folder.name + ".toc")).read_text().splitlines():
    if entry.endswith(".lua"):
        lua.execute((folder / entry).read_text("utf-8"), folder.name, lua.globals().S, name=entry)
lua.execute((root / "tests/battleground_stats_tests.lua").read_text("utf-8"), name="battleground_stats_tests.lua")
