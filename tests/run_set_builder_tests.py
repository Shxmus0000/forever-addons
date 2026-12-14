"""Run the release TOC and exercise actual catalog, planner and window in Lua 5.1."""
from pathlib import Path
import sys
import subprocess

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

runtime = LuaRuntime(unpack_returned_tuples=True)
tests = ROOT / "addons/tests"
runtime.execute((tests / "wow_mock.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_model_mock.lua").read_text("utf-8"))
folder = ROOT / "addons/ForeverSetBuilder"
namespace = runtime.table()
for line in (folder / "ForeverSetBuilder.toc").read_text().splitlines():
    if line.endswith(".lua"):
        runtime.execute((folder / line).read_text("utf-8"), folder.name, namespace)
runtime.globals().B = namespace
runtime.execute((tests / "set_builder_consumable_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_tooltip_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_ammo_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_stat_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_projection_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_planning_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_stock_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_guided_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_effect_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_preview_tests.lua").read_text("utf-8"))
runtime.execute((tests / "talent_guide_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_loot_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_class_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_equipped_tests.lua").read_text("utf-8"))
runtime.execute((tests / "set_builder_custom_tests.lua").read_text("utf-8"))
subprocess.run([sys.executable,str(tests / "test_set_item_effects.py")],check=True)
subprocess.run([sys.executable,str(tests / "test_set_level_talents.py")],check=True)
subprocess.run([sys.executable,str(tests / "test_set_twink_guide.py")],check=True)
