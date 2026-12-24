"""Exercise the shipped chat manifest and client interactions under Lua 5.1."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

folder = root / "ForeverChat"
lua = LuaRuntime(unpack_returned_tuples=True)
for mock in ("wow_mock.lua", "meter_mock.lua", "chat_mock.lua"):
    lua.execute((root / "tests" / mock).read_text("utf-8"), name=mock)
lua.globals().C = lua.table()
for entry in (folder / "ForeverChat.toc").read_text("utf-8").splitlines():
    if entry.endswith(".lua"):
        lua.execute((folder / entry).read_text("utf-8"), folder.name, lua.globals().C, name=entry)
lua.execute((root / "tests/chat_tests.lua").read_text("utf-8"), name="chat_tests.lua")
