"""Package the unsigned iPad bundle without moving it between WSL filesystems."""
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


app = Path("xtool/Wing.app")
ipa = app.with_suffix(".ipa")
metadata = plistlib.loads((app / "Info.plist").read_bytes())
executable = app / metadata["CFBundleExecutable"]
if not executable.is_file() or not executable.stat().st_size:
    raise SystemExit("Exécutable Wing absent ou vide.")

with TemporaryDirectory(dir=app.parent) as tmp:
    output = Path(tmp) / ipa.name
    with ZipFile(output, "w") as archive:
        for path in sorted(app.rglob("*")):
            if path.is_symlink():
                raise SystemExit(f"Lien symbolique inattendu dans le paquet : {path}")
            if not path.is_file():
                continue
            entry = ZipInfo.from_file(path, Path("Payload") / path.relative_to(app.parent))
            # DrvFS often reports every file as executable. Normalize iOS file modes.
            entry.create_system = 3
            entry.external_attr = (0o100755 if path == executable else 0o100644) << 16
            archive.writestr(entry, path.read_bytes(), compress_type=ZIP_DEFLATED)
    with ZipFile(output) as archive:
        if archive.testzip() is not None:
            raise SystemExit("Archive IPA corrompue.")
    output.replace(ipa)
print(f"Archive iPad non signée : {ipa}")
