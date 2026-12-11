"""Exercise account-wide storage snapshots and shipped UI under Lua 5.1."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

for test in ("bank_alt_tests.lua", "bank_alt_ui_tests.lua"):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute((root / "tests/wow_mock.lua").read_text("utf-8"))
    lua.globals().B = lua.table()
    folder = root / "ForeverBankAlt"
    for entry in (folder / "ForeverBankAlt.toc").read_text().splitlines():
        if entry.endswith(".lua"):
            lua.execute((folder / entry).read_text("utf-8"), folder.name, lua.globals().B, name=entry)
    lua.execute((root / "tests" / test).read_text("utf-8"), name=test)
