"""Package an addon manifest, its Lua modules and its player guide."""
from zipfile import ZipFile, ZIP_DEFLATED

from install_release import release_files
from release import ADDONS, manifest, version


def package(addon):
    root = ADDONS / addon
    toc = manifest(addon).name
    content = (root / toc).read_text(encoding="utf-8")
    number = version(content)
    names = [toc, "README.md", "Media/Logo.tga", *(line for line in content.splitlines() if line.endswith(".lua"))]
    expected = {name: (root / name).read_bytes() for name in names}
    archive = ADDONS.parent / "outputs" / f"{addon}-{number}.zip"
    archive.parent.mkdir(exist_ok=True)
    with ZipFile(archive, "w", ZIP_DEFLATED) as output:
        for name in names:
            output.write(root / name, f"{addon}/{name}")
    if release_files(archive.read_bytes(), addon, number) != expected:
        raise ValueError("Packaged files differ from the source")
    print(f"Verified {archive} ({len(names)} files)")
