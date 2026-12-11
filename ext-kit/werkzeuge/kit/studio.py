"""Lokale Oberfläche für den Arbeitsordner, mit denselben Regeln wie der Baukasten."""
from html import escape
from http.server import BaseHTTPRequestHandler, HTTPServer
from os import fstat
from pathlib import Path
from secrets import compare_digest, token_urlsafe
from shutil import copyfileobj
from typing import cast
from urllib.parse import parse_qs, urlencode, urlsplit
import webbrowser

from . import arbeit, bauen, einbau, pruefen, studiodateien, vorlagen
from .common import Abbruch


def editor(ordner: Path, formular: str, name: str, entwurf: tuple[str, str] | None) -> str:
    dateien = studiodateien.quelldateien(ordner)
    if not dateien:
        return ""
    optionen = "".join(
        f'<option{" selected" if p == name else ""}>{escape(p)}</option>' for p in sorted(dateien)
    )
    auswahl = f'<form method="get" action="/datei"><label>Datei <select name="name">{optionen}</select></label><button>Öffnen</button></form>'
    bearbeiten = ""
    if name in dateien:
        try:
            text, fassung = entwurf if entwurf is not None else studiodateien.text_und_fassung(dateien[name])
            neu_laden = "/datei?" + urlencode({"name": name})
            bearbeiten = f"""<form class="editor" method="post" action="/speichern">{formular}
<input type="hidden" name="datei" value="{escape(name)}">
<input type="hidden" name="fassung" value="{escape(fassung)}">
<label for="quelltext">{escape(name)}</label>
<textarea id="quelltext" name="inhalt" rows="18" spellcheck="false">
{escape(text)}</textarea>
<button>Speichern und prüfen</button><a href="{escape(neu_laden)}">Datei neu laden</a></form>"""
        except Abbruch as fehler:
            bearbeiten = f"<p>{escape(str(fehler))}</p>"
    return f"<section><h2>Quelldateien bearbeiten</h2>{auswahl}{bearbeiten}</section>"


def seite(ordner: Path, token: str, bericht: str = "", export: str = "", datei: str = "",
          entwurf: tuple[str, str] | None = None) -> str:
    projekt = arbeit.Arbeit(ordner)
    name = escape(str(projekt.cfg.get("name", ordner.name)))
    karten = ", ".join(sorted(projekt.karten)) or "Keine"
    optionen = "".join(f'<option value="{art}">{escape(text)}</option>' for art, text in vorlagen.BESCHREIBUNG.items())
    formular = f'<input type="hidden" name="token" value="{token}">'
    ergebnis = f'<section><h2>Ergebnis</h2><pre>{escape(bericht)}</pre></section>' if bericht else ""
    download = f'<p><a href="/export.zip">{escape(export)} herunterladen</a></p>' if export else ""
    return f"""<!doctype html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>{name} · Mistria Together Studio</title>
<style>
:root {{ color-scheme: light; font-family: system-ui, sans-serif; color: #233935; background: #f4f3ea; }}
main {{ max-width: 56rem; margin: 3rem auto; padding: 0 1.25rem; }}
header {{ border-bottom: 2px solid #89aa93; margin-bottom: 1.5rem; }}
section {{ background: white; border: 1px solid #c8d8ca; border-radius: .6rem; padding: 1rem 1.25rem; margin: 1rem 0; }}
dl {{ display: grid; grid-template-columns: max-content 1fr; gap: .5rem 1rem; }}
dd, pre, .pfad {{ margin: 0; overflow-wrap: anywhere; }} pre {{ white-space: pre-wrap; }}
form, label {{ display: flex; flex-wrap: wrap; align-items: center; gap: .6rem; }}
button, select, input {{ font: inherit; padding: .5rem .7rem; border: 1px solid #577565; border-radius: .3rem; }}
button {{ cursor: pointer; color: white; background: #325f4a; }} :focus-visible {{ outline: 3px solid #b77126; outline-offset: 3px; }}
.editor {{ margin-top: 1em; }} textarea {{ box-sizing: border-box; width: 100%; padding: .75rem; background: #fafbf7; }}
</style></head>
<body><main>
<header><p>Mistria Together Studio</p><h1>{name}</h1><p class="pfad">{escape(str(ordner))}</p></header>
<section><h2>Paketinhalt</h2><dl>
<dt>Orte</dt><dd>{escape(karten)}</dd>
<dt>Gesprächsdateien</dt><dd>{len(projekt.dialoge) + len(projekt.dialog_raw)}</dd>
<dt>Szenendateien</dt><dd>{len(projekt.szenen)}</dd>
</dl><form method="post" action="/pruefen">{formular}<button>Arbeitsordner prüfen</button></form></section>
<section><h2>Baustein anlegen</h2><form method="post" action="/neu">{formular}
<label>Art <select name="art">{optionen}</select></label>
<label>Kennung <input name="name" required maxlength="24" pattern="[a-z][a-z0-9_]*" placeholder="baecker"></label>
<button>Anlegen</button></form></section>
{editor(ordner, formular, datei, entwurf)}
<section><h2>Paket bauen</h2><form method="post">{formular}
<button formaction="/bauen">Paket bauen</button><button formaction="/export">Weitergabe-ZIP erstellen</button></form>
{download}</section>
{ergebnis}
</main></body></html>"""


def handler_fuer(ordner: Path, token: str) -> type[BaseHTTPRequestHandler]:
    export: Path | None = None

    class StudioHandler(BaseHTTPRequestHandler):
        timeout = 5

        def sende(self, status: int, text: str) -> None:
            daten = text.encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(daten)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'")
            self.end_headers()
            self.wfile.write(daten)

        def lokaler_host(self) -> bool:
            server = cast(HTTPServer, self.server)
            return self.headers.get("Host") == f"127.0.0.1:{server.server_port}"

        def seite_senden(self, status: int, bericht: str = "", datei: str = "",
                         entwurf: tuple[str, str] | None = None) -> None:
            self.sende(status, seite(ordner, token, bericht, export.name if export is not None else "", datei, entwurf))

        def download(self) -> None:
            if export is None or not export.resolve().is_relative_to(ordner.resolve()) or export.is_symlink():
                self.send_error(404)
                return
            try:
                datei = export.open("rb")
            except OSError:
                self.send_error(404)
                return
            with datei:
                self.send_response(200)
                self.send_header("Content-Type", "application/zip")
                self.send_header("Content-Disposition", f'attachment; filename="{export.name}"')
                self.send_header("Content-Length", str(fstat(datei.fileno()).st_size))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                copyfileobj(datei, self.wfile)

        def do_GET(self) -> None:
            if not self.lokaler_host():
                self.send_error(403)
                return
            try:
                ziel = urlsplit(self.path)
            except ValueError:
                self.send_error(400)
                return
            if ziel.path == "/":
                self.seite_senden(200)
            elif ziel.path == "/export.zip":
                self.download()
            elif ziel.path == "/datei":
                try:
                    name = parse_qs(ziel.query, max_num_fields=1).get("name", [""])[0]
                except ValueError:
                    self.send_error(400)
                    return
                if name in studiodateien.quelldateien(ordner):
                    self.seite_senden(200, datei=name)
                else:
                    self.send_error(404)
            else:
                self.send_error(404)

        def do_POST(self) -> None:
            nonlocal export
            try:
                laenge = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                laenge = 0
            limit = 3 * studiodateien.MAX_TEXT_BYTES + 4096 if self.path == "/speichern" else 4096
            if not self.lokaler_host() or not (0 < laenge <= limit) or self.headers.get_content_type() != "application/x-www-form-urlencoded":
                self.send_error(403)
                return
            try:
                werte = parse_qs(self.rfile.read(laenge).decode("ascii"), max_num_fields=4, keep_blank_values=True, errors="strict")
                if not compare_digest(werte.get("token", [""])[0].encode("utf-8"), token.encode("ascii")):
                    self.send_error(403)
                    return
            except (UnicodeError, ValueError):
                self.send_error(400)
                return
            datei = ""
            entwurf = None
            try:
                if self.path == "/pruefen":
                    bericht = pruefen.pruefen(ordner)
                    text = bericht.voll() if bericht.fehler or bericht.hinweise else "Alles in Ordnung."
                elif self.path == "/neu":
                    art, name = werte.get("art", [""])[0], werte.get("name", [""])[0]
                    if art not in vorlagen.TYPEN:
                        raise Abbruch("Wähle eine Art aus der Liste.")
                    vorlagen.neu(ordner, art, name)
                    text = f"Baustein „{name}“ angelegt. Prüfe den Arbeitsordner nach dem Bearbeiten."
                elif self.path == "/bauen":
                    paket = bauen.baue_geprueft(ordner)
                    text = f"Fassung {paket['fassung']} gebaut. {paket['dateien']} Dateien, Kennung {paket['pruefsumme']}."
                elif self.path == "/export":
                    export = einbau.erstelle_weitergabe(ordner)
                    text = f"Weitergabe-ZIP erstellt: {export.relative_to(ordner)}"
                elif self.path == "/speichern":
                    datei = werte.get("datei", [""])[0]
                    pfad = studiodateien.quelldateien(ordner).get(datei)
                    if pfad is None or "inhalt" not in werte or "fassung" not in werte:
                        self.send_error(404)
                        return
                    entwurf = (werte["inhalt"][0], werte["fassung"][0])
                    studiodateien.speichere_datei(pfad, entwurf[1], entwurf[0])
                    entwurf = None
                    bericht = pruefen.pruefen(ordner)
                    text = f"{datei} gespeichert.\n\n" + (bericht.voll() if bericht.fehler or bericht.hinweise else "Alles in Ordnung.")
                else:
                    self.send_error(404)
                    return
            except Abbruch as fehler:
                self.seite_senden(400, str(fehler), datei, entwurf)
                return
            except OSError as fehler:
                self.seite_senden(500, str(fehler), datei, entwurf)
                return
            self.seite_senden(200, text, datei)

    return StudioHandler


def starten(ordner: Path, port: int, browser: bool) -> int:
    if not 0 <= port <= 65535:
        raise Abbruch("Der Port muss zwischen 0 und 65535 liegen.")
    token = token_urlsafe(32)
    try:
        server = HTTPServer(("127.0.0.1", port), handler_fuer(ordner, token))
    except OSError as fehler:
        raise Abbruch(f"Studio konnte den lokalen Server nicht starten ({fehler}).") from fehler
    with server:
        adresse = f"http://127.0.0.1:{server.server_port}/"
        print(f"Mistria Together Studio: {adresse}", flush=True)
        if browser:
            webbrowser.open(adresse)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
    return 0
