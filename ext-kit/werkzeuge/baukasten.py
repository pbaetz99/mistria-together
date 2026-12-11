"""Baukasten-Werkzeug von Mistria Together. Aufruf: python baukasten.py <befehl> [Arbeitsordner] [Optionen]
Befehle: einrichten, holen, pruefen, bauen, ausprobieren, weitergeben, einbauen, entfernen, staende, fehlerbericht, neu, selbsttest.
Die Starter (.bat/.sh im Arbeitsordner) rufen dieses Programm auf; Fehler erscheinen als deutscher Text, nie als Python-Meldung."""
import argparse, os, sys, traceback
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
os.environ.setdefault("PYTHONUTF8", "1")
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

from kit.common import Abbruch, KIT_ROOT, say, schritt, ok, fehlt, achtung  # noqa: E402


def ordner_von(a):
    p = Path(a.ordner).resolve() if a.ordner else Path.cwd()
    if not (p / "erweiterung.toml").exists() and not (p / "kit-arbeit.txt").exists():
        raise Abbruch(f"In '{p}' liegt keine Erweiterung (die Datei erweiterung.toml fehlt). Starte das Werkzeug über die Dateien im Arbeitsordner.")
    return p


def cmd_pruefen(a):
    from kit import pruefen
    o = ordner_von(a)
    b = pruefen.pruefen(o, a.geloescht_ok)
    (o / "Pruefbericht.txt").write_text(b.voll() + "\n" if (b.fehler or b.hinweise) else "Alles in Ordnung.\n", encoding="utf-8")
    say(b.text() if (b.fehler or b.hinweise) else "Alles in Ordnung. Nichts zu reparieren.")
    from kit import arbeit, tiledprojekt
    ar = arbeit.Arbeit(o)
    if tiledprojekt.aktualisiere(o, ar.eigene_orte(), ar.ids.get("orte", set())):
        say("\nDie Auswahlliste der Orte in Tiled wurde aktualisiert. Wenn Tiled offen ist: einmal schließen und neu öffnen, dann steht die Liste in der Tür-Eigenschaft 'ziel'.")
    if b.fehler:
        say(f"\n{len(b.fehler)} Sache(n) müssen repariert werden. Der volle Bericht steht in Pruefbericht.txt.")
        return 1
    say("\nDie Prüfung ist bestanden." + (f" ({len(b.hinweise)} Hinweis(e) zur Information.)" if b.hinweise else ""))
    return 0


def cmd_bauen(a):
    from kit.bauen import baue_geprueft
    try:
        r = baue_geprueft(ordner_von(a), a.geloescht_ok)
    except Abbruch as fehler:
        say(str(fehler))
        return 1
    ok(f"Erweiterung '{r['name']}' gebaut: Fassung {r['fassung']}, {r['dateien']} Dateien (Kennung {r['pruefsumme']}).")
    return 0


def cmd_neu(a):
    from kit import vorlagen
    return vorlagen.neu(ordner_von(a), a.typ, a.name)


def cmd_einrichten(a):
    from kit import einbau
    o = Path(a.ordner).resolve() if a.ordner else Path.cwd()
    return einbau.einrichten(a, o)


def cmd_selbsttest(a):
    import selbsttest
    return selbsttest.laufen(a)


def cmd_studio(a):
    from kit import studio
    return studio.starten(ordner_von(a), a.port, not a.ohne_browser)


def lazy(modul, funktion, ohne_arbeitsordner=False):
    """ohne_arbeitsordner: Befehle, die nur das Spiel betreffen (Einbau eines fremden Pakets, Entfernen) und keine eigene Erweiterung brauchen."""
    def f(a):
        import importlib
        o = Path(a.ordner or ".").resolve() if ohne_arbeitsordner else ordner_von(a)
        return getattr(importlib.import_module("kit." + modul), funktion)(a, o)
    return f


def main(argv=None):
    ap = argparse.ArgumentParser(prog="baukasten")
    sp = ap.add_subparsers(dest="cmd", required=True)
    def add(name, fn, *extra):
        p = sp.add_parser(name)
        p.add_argument("ordner", nargs="?")
        for e in extra:
            p.add_argument(*e[0], **e[1])
        p.set_defaults(fn=fn)
        return p
    add("pruefen", cmd_pruefen, (["--geloescht-ok"], {"action": "store_true"}))
    add("bauen", cmd_bauen, (["--geloescht-ok"], {"action": "store_true"}))
    add("holen", lazy("holen", "holen"), (["--spiel"], {"help": "Spielordner (sonst automatisch)"}), (["--nach"], {"help": "Zielordner (sonst spielinhalte im Arbeitsordner)"}))
    add("ausprobieren", lazy("einbau", "ausprobieren"), (["--spiel"], {}), (["--mods"], {}), (["--momi"], {}), (["--ohne-start"], {"action": "store_true"}))
    add("weitergeben", lazy("einbau", "weitergeben"))
    add("einbauen", lazy("einbau", "einbauen", True), (["--paket"], {}), (["--spiel"], {}), (["--mods"], {}), (["--momi"], {}))
    add("entfernen", lazy("einbau", "entfernen", True), (["--spiel"], {}), (["--mods"], {}), (["--momi"], {}))
    add("staende", lazy("einbau", "staende"), (["--spiel"], {}), (["--wiederherstellen"], {}), (["--momi"], {}))
    add("fehlerbericht", lazy("einbau", "fehlerbericht"), (["--spiel"], {}))
    add("einrichten", cmd_einrichten, (["--spiel"], {}), (["--mods"], {}), (["--momi"], {}))
    p = add("neu", cmd_neu); p.add_argument("typ", nargs="?"); p.add_argument("name", nargs="?")
    add("selbsttest", cmd_selbsttest, (["--lab"], {"help": "Ordner mit geholten Spielinhalten aus einer Laborinstallation"}), (["--tiled"], {"action": "store_true"}))
    add("studio", cmd_studio, (["--port"], {"type": int, "default": 0}),
        (["--ohne-browser"], {"action": "store_true"}))
    a = ap.parse_args(argv)
    try:
        return a.fn(a) or 0
    except Abbruch as e:
        say(f"\n{e}")
        return 2
    except KeyboardInterrupt:
        say("\nAbgebrochen. Es wurde nichts am Spiel verändert, das nicht schon fertig war.")
        return 130
    except Exception:
        log = Path(a.ordner or ".").resolve() / "Werkzeug-Fehler.txt"
        for ziel in (log, KIT_ROOT / "Werkzeug-Fehler.txt"):     # ohne Arbeitsordner (zum Beispiel beim Einbau einer fremden Erweiterung) landet sie im Baukasten-Ordner
            try:
                ziel.write_text(traceback.format_exc(), encoding="utf-8")
                log = ziel
                break
            except OSError:
                continue
        say("\nDas Werkzeug ist auf einen unerwarteten Fehler gestoßen. Es wurde nichts am Spiel verändert.\n"
            f"Schicke die Datei 'Werkzeug-Fehler.txt' (sie liegt in {log.parent}) an die Person, die dir den Baukasten gegeben hat.")
        return 3


if __name__ == "__main__":
    sys.exit(main())
