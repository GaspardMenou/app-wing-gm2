"""Windows CI only. Exercise the packaged helper and startup handshake in a disposable folder."""
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "PC"))
import updates

source = Path("Livrables") / updates.EXE
subprocess.run([source, "--smoke-test", "--expect-version", "v" + updates.VERSION], check=True, timeout=60)
for success in (True, False):
    with tempfile.TemporaryDirectory() as root:
        current = Path(root) / updates.EXE
        shutil.copyfile(source, current)
        folder = Path(tempfile.mkdtemp(dir=root, prefix=".wing-update-"))
        helper = folder / updates.EXE
        shutil.copyfile(source, helper)
        candidate = folder / "new.exe"
        if success:
            shutil.copyfile(source, candidate)
        else:
            candidate.write_bytes(b"not an executable")
        digest = hashlib.sha256(candidate.read_bytes()).hexdigest()
        result = subprocess.run([helper, "--apply-update", digest, "--smoke-test", "--mac", "--updates",
                                 "--simulate", "127.0.0.1"], timeout=100)
        assert result.returncode == (0 if success else 1)
        assert current.read_bytes() == source.read_bytes()
        # The independent one-file smoke process exits after acknowledging the swap.
        for _ in range(300):
            try:
                current.unlink()
                break
            except PermissionError:
                time.sleep(.1)
        assert not current.exists()
        if success:
            assert not folder.exists()
        print("WingRelay.exe ·", "relance vérifiée" if success else "restauration vérifiée")
