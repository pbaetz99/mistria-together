"""UTF-8-Quelldateien des Arbeitsordners im Studio bearbeiten."""
from codecs import BOM_UTF8
from hashlib import sha256
from os import chmod
from pathlib import Path
from stat import S_IMODE
from tempfile import NamedTemporaryFile

from .common import Abbruch

MAX_TEXT_BYTES = 256 * 1024
QUELLEN = ("erweiterung.toml", "tabellen/*.toml", "spieldaten/**/*.toml",
           "gespraeche/*.txt", "gespraeche/*.c.toml", "szenen/*.txt")


def quelldateien(ordner: Path) -> dict[str, Path]:
    wurzel = ordner.resolve()
    dateien = {}
    for muster in QUELLEN:
        for datei in ordner.glob(muster):
            if datei.is_file() and datei.resolve().is_relative_to(wurzel):
                name = datei.relative_to(ordner)
                if all(not (ordner / Path(*name.parts[:i])).is_symlink() for i in range(1, len(name.parts) + 1)):
                    dateien[name.as_posix()] = datei
    return dateien


def lese_datei(datei: Path) -> bytes:
    with datei.open("rb") as quelle:
        daten = quelle.read(MAX_TEXT_BYTES + 1)
    if len(daten) > MAX_TEXT_BYTES:
        raise Abbruch("Die Datei ist zu groß für den Editor. Öffne sie in deinem Texteditor.")
    return daten


def text_und_fassung(datei: Path) -> tuple[str, str]:
    daten = lese_datei(datei)
    try:
        return daten.decode("utf-8-sig"), sha256(daten).hexdigest()
    except UnicodeDecodeError as fehler:
        raise Abbruch("Die Datei ist nicht als UTF-8 gespeichert. Stelle die Kodierung in deinem Texteditor um.") from fehler


def speichere_datei(datei: Path, erwartete_fassung: str, text: str) -> None:
    vorher = lese_datei(datei)
    if sha256(vorher).hexdigest() != erwartete_fassung:
        raise Abbruch("Die Datei wurde seit dem Öffnen geändert. Kopiere deinen Entwurf und lade die aktuelle Datei neu.")
    zeile = b"\r\n" if vorher.count(b"\r\n") > vorher.count(b"\n") / 2 else b"\n"
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    daten = text.encode("utf-8").replace(b"\n", zeile)
    if vorher.startswith(BOM_UTF8):
        daten = BOM_UTF8 + daten
    if len(daten) > MAX_TEXT_BYTES:
        raise Abbruch("Der Text ist zu groß für den Editor.")
    if daten == vorher:
        return
    with NamedTemporaryFile(dir=datei.parent, prefix=".studio-", delete=False) as ziel:
        tmp = Path(ziel.name)
    try:
        tmp.write_bytes(daten)
        chmod(tmp, S_IMODE(datei.stat().st_mode))
        if lese_datei(datei) != vorher:
            raise Abbruch("Die Datei wurde während des Speicherns geändert. Kopiere deinen Entwurf und lade die Datei neu.")
        tmp.replace(datei)
    finally:
        tmp.unlink(missing_ok=True)
