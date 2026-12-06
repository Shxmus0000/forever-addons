"""Build the companion and a two-folder installation ZIP with its matching host."""
from pathlib import Path
import subprocess
import sys
from zipfile import ZIP_DEFLATED, ZipFile

addons = Path(__file__).resolve().parents[1]
output = addons.parent / "outputs"


def manifest(name):
    lines = (addons / name / f"{name}.toc").read_text(encoding="utf-8").splitlines()
    version = next(line.split()[-1] for line in lines if line.startswith("## Version:"))
    return version, [f"{name}.toc", *(line for line in lines if line.endswith(".lua")), "README.md", "Media/Logo.tga"]


def verify(path, files):
    with ZipFile(path) as archive:
        assert archive.testzip() is None and sorted(archive.namelist()) == sorted(files)
        for name, data in files.items():
            assert archive.read(name) == data, name


subprocess.run([sys.executable, str(addons / "tools/package_addon.py")], check=True)
name = "ForeverProfessionPlans"
version, names = manifest(name)
files = {f"{name}/{filename}": (addons / name / filename).read_bytes() for filename in names}
companion = output / f"{name}-{version}.zip"
with ZipFile(companion, "w", ZIP_DEFLATED) as archive:
    for filename, data in files.items():
        archive.writestr(filename, data)
verify(companion, files)

host_version, _ = manifest("ForeverProfit")
with ZipFile(output / f"ForeverProfit-{host_version}.zip") as host:
    files.update({filename: host.read(filename) for filename in host.namelist()})
bundle = output / f"ForeverProfit-{host_version}-with-ProfessionPlans-{version}.zip"
with ZipFile(bundle, "w", ZIP_DEFLATED) as archive:
    for filename, data in files.items():
        archive.writestr(filename, data)
verify(bundle, files)
print(f"Verified {companion.name} and {bundle.name} ({len(files)} bundled files).")
