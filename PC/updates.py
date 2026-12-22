"""Install only a named Wing release, locally, with no remote path or command."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.request import Request, urlopen

VERSION = "0.5.2-alpha.4"
REPO = "GaspardMenou/app-wing-gm2"
EXE = "WingRelay.exe"
MAX_BYTES = 128 * 1024 * 1024
TAG = re.compile(r"v(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})(?:-alpha\.([1-9][0-9]{0,3}))?")


def version(tag):
    match = TAG.fullmatch(tag)
    if not match:
        raise ValueError("Version Wing invalide")
    major, minor, patch, alpha = match.groups()
    return int(major), int(minor), int(patch), int(alpha) if alpha else 10000


def supported():
    return sys.platform == "win32" and getattr(sys, "frozen", False) and Path(sys.executable).name == EXE


def fetch(url):
    response = urlopen(Request(url, headers={"User-Agent": "WingRelay/" + VERSION}), timeout=20)
    if not response.url.startswith("https://"):
        response.close()
        raise ValueError("HTTPS requis")
    return response


def download(tag, destination):
    if version(tag) <= version("v" + VERSION):
        raise ValueError("Version déjà installée ou antérieure")
    with fetch(f"https://api.github.com/repos/{REPO}/releases/tags/{tag}") as response:
        release = json.loads(response.read(1024 * 1024))
    if release["tag_name"] != tag or release["draft"] is not False or not release["published_at"]:
        raise ValueError("Version non publiée")
    asset, = [a for a in release["assets"] if a["name"] == EXE]
    url = f"https://github.com/{REPO}/releases/download/{tag}/{EXE}"
    size = asset["size"]
    if (asset["browser_download_url"] != url or asset["state"] != "uploaded"
            or type(size) is not int or not 0 < size <= MAX_BYTES
            or not re.fullmatch(r"sha256:[0-9a-f]{64}", asset["digest"] or "")):
        raise ValueError("Fichier de version invalide")
    digest = hashlib.sha256()
    deadline = time.monotonic() + 150
    with fetch(url) as response, destination.open("xb") as file:
        while chunk := response.read(256 * 1024):
            if file.tell() + len(chunk) > size or time.monotonic() > deadline:
                raise ValueError("Téléchargement interrompu")
            file.write(chunk)
            digest.update(chunk)
        if file.tell() != size or "sha256:" + digest.hexdigest() != asset["digest"]:
            raise ValueError("Vérification du fichier impossible")
    return digest.hexdigest()


def launch(exe, *args, receipt=None):
    # Independent PyInstaller one-file instance, even after this process exits.
    env = dict(os.environ, PYINSTALLER_RESET_ENVIRONMENT="1")
    env.pop("WING_STARTUP", None)
    if receipt:
        env["WING_STARTUP"] = str(receipt)
    return subprocess.Popen([str(exe), *args], env=env)


def prepare(tag, current):
    folder = Path(tempfile.mkdtemp(prefix=".wing-update-", dir=current.parent))
    try:
        candidate = folder / "new.exe"
        digest = download(tag, candidate)
        check = launch(candidate, "--smoke-test", "--expect-version", tag)
        if check.wait(timeout=45) != 0:
            raise ValueError("Échec du test de démarrage")
        # A copy of the running, trusted version performs the swap and recovery.
        shutil.copyfile(current, folder / EXE)
        return folder, digest
    except Exception:
        shutil.rmtree(folder, ignore_errors=True)
        raise


def replace_when_free(source, target):
    # Windows releases the file only after the one-file bootloader exits.
    for _ in range(150):
        try:
            source.replace(target)
            return
        except PermissionError:
            time.sleep(.2)
    raise TimeoutError("Exécutable occupé")


def apply(helper, digest, args):
    folder = helper.parent
    if helper.name != EXE or not folder.name.startswith(".wing-update-"):
        return 1
    current = folder.parent / EXE
    candidate = folder / "new.exe"
    receipt = folder / "ready"
    replaced = False
    try:
        with candidate.open("rb") as file:
            if hashlib.file_digest(file, "sha256").hexdigest() != digest:
                raise ValueError("Fichier modifié")
        replace_when_free(candidate, current)
        replaced = True
        child = launch(current, *args, receipt=receipt)
        for _ in range(300):
            if child.poll() is not None:
                break
            if receipt.exists():
                receipt.rename(folder / "accepted")
                return 0
            time.sleep(.2)
    except (OSError, ValueError):
        pass
    # The candidate cannot accept an iPad until we acknowledge startup.
    if replaced:
        shutil.copyfile(helper, candidate)
        replace_when_free(candidate, current)
    launch(current, *args, "--rollback")
    return 1


def confirm_startup(receipt):
    folder = receipt.parent
    if (folder.parent != Path(sys.executable).parent or not folder.name.startswith(".wing-update-")
            or receipt.name != "ready" or folder.is_symlink() or folder.is_junction()):
        raise ValueError("Dossier de mise à jour inattendu")
    receipt.touch(exist_ok=False)
    for _ in range(100):
        if (folder / "accepted").exists():
            # The helper may still be releasing its own executable on Windows.
            for _ in range(30):
                try:
                    (folder / EXE).unlink(missing_ok=True)
                    (folder / "accepted").unlink(missing_ok=True)
                    folder.rmdir()
                    break
                except OSError:
                    time.sleep(.1)
            return
        time.sleep(.1)
    raise TimeoutError("Démarrage non confirmé")
