"""Load the shipped addon in Lua 5.1 and exercise unowned professions and native handoff."""
from pathlib import Path
import sys

addons = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(addons.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute((addons / "tests/wow_mock.lua").read_text("utf-8"))
name = "ForeverProfessionBrowser"
ns = lua.table()
for line in (addons / name / f"{name}.toc").read_text("utf-8").splitlines():
    if line.endswith(".lua"):
        lua.execute((addons / name / line).read_text("utf-8"), name, ns, name=line)
lua.globals().B = ns
lua.execute((addons / "tests/profession_browser_tests.lua").read_text("utf-8"))
