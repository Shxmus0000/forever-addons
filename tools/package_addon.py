"""Build and verify a distributable containing only addon files and its usage guide."""
from pathlib import Path
import re
import struct
from zipfile import ZipFile, ZIP_DEFLATED

ADDONS = Path(__file__).resolve().parents[1]
source = ADDONS / "ForeverProfit"
manifest = (source / "ForeverProfit.toc").read_text(encoding="utf-8")
version = re.search(r"^## Version: (.+)$", manifest, re.M)[1].strip()
names = ["ForeverProfit.toc"] + [line.strip() for line in manifest.splitlines() if line.strip().endswith((".lua", ".xml"))]
assert len(names) == len(set(names))
assert all((source / name).is_file() for name in names)
assert "AuctionMaster" not in manifest
for name in names:
    assert "AuctionMaster" not in (source / name).read_text(encoding="utf-8")
media = sorted(path.relative_to(source).as_posix() for path in (source / "Media").glob("*.tga"))
assert "Media/Logo.tga" in media, "The branded UI requires its logo texture"
logo = (source / "Media/Logo.tga").read_bytes()
width, height = struct.unpack_from("<HH", logo, 12)
assert logo[1:3] == bytes((0, 2)) and logo[16] in (24, 32), "Logo must be an uncompressed true-color TGA"
assert width == height == 256 and len(logo) >= 18 + width * height * (logo[16] // 8)
names += media
archive = ADDONS.parent / "outputs" / f"ForeverProfit-{version}.zip"
archive.parent.mkdir(exist_ok=True)
with ZipFile(archive, "w", ZIP_DEFLATED) as z:
    for name in names:
        z.write(source / name, f"ForeverProfit/{name}")
    z.write(ADDONS / "README.md", "ForeverProfit/README.md")
with ZipFile(archive) as z:
    assert z.testzip() is None
    assert set(z.namelist()) == {f"ForeverProfit/{name}" for name in names} | {"ForeverProfit/README.md"}
    assert all(name.startswith("ForeverProfit/") for name in z.namelist())
    assert z.read("ForeverProfit/README.md") == (ADDONS / "README.md").read_bytes()
    for name in names:
        assert z.read(f"ForeverProfit/{name}") == (source / name).read_bytes()
print(f"Verified {archive}: {len(names)} addon files plus guide; {archive.stat().st_size} bytes")
