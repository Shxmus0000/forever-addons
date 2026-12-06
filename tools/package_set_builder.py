"""Package the shipping addon files and check their exact archived contents."""
from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile

addons = Path(__file__).resolve().parents[1]
folder = addons / "ForeverSetBuilder"
toc = folder / "ForeverSetBuilder.toc"
manifest = toc.read_text(encoding="utf-8")
version = re.search(r"^## Version: (\S+)$", manifest, re.M)[1]
files = [toc.name, "README.md", "DataNotices.txt", "COPYING.txt", "Media/Logo.tga"]
files += [line for line in manifest.splitlines() if line and not line.startswith("#")]
assert len(files) == len(set(files))
archive = addons.parent / f"outputs/ForeverSetBuilder-{version}.zip"
archive.parent.mkdir(exist_ok=True)
with ZipFile(archive, "w", ZIP_DEFLATED) as z:
    for name in files:
        z.write(folder / name, f"{folder.name}/{name}")
with ZipFile(archive) as z:
    assert z.testzip() is None
    assert len(z.namelist()) == len(files)
    for name in files:
        assert z.read(f"{folder.name}/{name}") == (folder / name).read_bytes()
print(f"Verified {archive} ({len(files)} files, {archive.stat().st_size:,} bytes)")
