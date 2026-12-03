"""Reuse the workspace talent snapshot and validated allocation engine."""
from pathlib import Path

root=Path(__file__).resolve().parents[2]
source=root/"addons/ForeverPartyQuest"
target=root/"addons/ForeverSetBuilder"
data=(source/"TalentData.lua").read_text("utf-8")
data=data.replace("addons/tools/build_talent_data.py","addons/tools/build_set_talents.py")
(target/"TalentData.lua").write_text(data,encoding="utf-8")
engine=(source/"Talents.lua").read_text("utf-8")
engine=engine.split("function Q.FollowTalentBuild")[0]
(target/"TalentEngine.lua").write_text(
    "-- Generated from ForeverPartyQuest/Talents.lua by build_set_talents.py.\n"+engine,
    encoding="utf-8")
print("Bundled the 44-build talent snapshot and shared allocation engine.")
