"""Execute the party addon, protocol, route and UI regressions under WoW's Lua 5.1."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'work/lua-test-runtime'))
from lupa.lua51 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute((ROOT / 'addons/tests/wow_mock.lua').read_text(encoding='utf-8'))
lua.execute((ROOT / 'addons/tests/party_quest_mock.lua').read_text(encoding='utf-8'))
addon = ROOT / 'addons/ForeverPartyQuest'
for line in (addon / 'ForeverPartyQuest.toc').read_text().splitlines():
    if line.endswith('.lua'):
        lua.execute('assert(loadstring(...))("ForeverPartyQuest", PQ)', (addon / line).read_text(encoding='utf-8'))
lua.execute((ROOT / 'addons/tests/party_quest_tests.lua').read_text(encoding='utf-8'))
lua.execute((ROOT / 'addons/tests/dungeon_quest_tests.lua').read_text(encoding='utf-8'))
lua.execute((ROOT / 'addons/tests/party_identity_tests.lua').read_text(encoding='utf-8'))
lua.execute((ROOT / 'addons/tests/quest_eligibility_tests.lua').read_text(encoding='utf-8'))
lua.execute((ROOT / 'addons/tests/instance_level_tests.lua').read_text(encoding='utf-8'))
lua.execute((ROOT / 'addons/tests/share_all_tests.lua').read_text(encoding='utf-8'))
print(f'{lua.globals().PQ_TESTS} party quest tests passed. All addon modules loaded under Lua 5.1.')
lua.execute((ROOT / 'addons/tests/talent_guide_tests.lua').read_text(encoding='utf-8'))
