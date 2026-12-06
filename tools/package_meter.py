"""Build a CurseForge-ready combat meter ZIP and verify every archived byte."""
from pathlib import Path
import re
from zipfile import ZipFile, ZIP_DEFLATED

ADDONS = Path(__file__).resolve().parents[1]
source = ADDONS / "ForeverMeter"
manifest = (source / "ForeverMeter.toc").read_text(encoding="utf-8")
version = re.search(r"^## Version: (.+)$", manifest, re.M)[1].strip()
names = ["ForeverMeter.toc", "README.md"] + [
    line.strip() for line in manifest.splitlines()
    if line.strip() and not line.strip().startswith("#")
]
assert len(names) == len(set(names))
assert all(re.fullmatch(r"[A-Za-z]+\.(lua|toc|md)", name) for name in names)
assert all((source / name).is_file() for name in names)
names.append("Media/Logo.tga")
archive = ADDONS.parent / "outputs" / f"ForeverMeter-{version}.zip"
archive.parent.mkdir(exist_ok=True)
with ZipFile(archive, "w", ZIP_DEFLATED) as z:
    for name in names:
        z.write(source / name, f"ForeverMeter/{name}")
with ZipFile(archive) as z:
    assert z.testzip() is None
    assert set(z.namelist()) == {f"ForeverMeter/{name}" for name in names}
    assert all(name.startswith("ForeverMeter/") for name in z.namelist())
    for name in names:
        assert z.read(f"ForeverMeter/{name}") == (source / name).read_bytes()
print(f"Verified {archive}: {len(names)} files, {archive.stat().st_size} bytes")
