"""Exercise the optional menu in isolation and load its shipped TOC in shared tests."""
from pathlib import Path
import sys

addons = Path(__file__).resolve().parents[1]
tests = addons / "tests"
sys.path.insert(0, str(addons / "tools"))
sys.path.insert(0, str(addons.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime
from release import BUILDERS

MENU = "ForeverMinimapMenu"


def load_menu(lua):
    manifests = {}
    for name in BUILDERS:
        lines = (addons / name / f"{name}.toc").read_text("utf-8").splitlines()
        manifests[name] = dict(line[3:].split(": ", 1) for line in lines if line.startswith("## ") and ": " in line)
    roster = manifests[MENU]["X-Forever-Launchers"].split(", ")
    launchers = {name for name, toc in manifests.items() if name != MENU and toc.get("X-Forever-Launcher") != "none"}
    assert len(roster) == len(set(roster)) and set(roster) == launchers
    lua.globals().menuMetadata = lambda name, key: manifests.get(name, {}).get(key)
    lua.execute("""
        C_AddOns = C_AddOns or {}
        C_AddOns.GetAddOnMetadata = function(name, key) return menuMetadata(name, key) end
        local frame = getmetatable(UIParent).__index
        frame.GetTexture = function(self) return self.texture end
        frame.IsMouseOver = function(self) return self.mouseOver or false end
    """)
    folder = addons / MENU
    ns = lua.table()
    for file in (folder / f"{MENU}.toc").read_text("utf-8").splitlines():
        if file.endswith(".lua"):
            lua.execute((folder / file).read_text("utf-8"), MENU, ns, name=file)
    return lua.globals().events.dispatch


if __name__ == "__main__":
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute((tests / "wow_mock.lua").read_text("utf-8"), name="wow_mock.lua")
    lua.globals().menuEvent = load_menu(lua)
    lua.execute((tests / "minimap_menu_tests.lua").read_text("utf-8"), name="minimap_menu_tests.lua")
