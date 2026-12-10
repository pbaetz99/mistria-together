"""Das Tiled-Projekt des Baukastens (Baukasten.tiled-project): Objektklassen und Auswahllisten. Die Liste 'Ziel' (alle Orte) schreibt die Prüfung neu."""
import json
from pathlib import Path

PROJEKT = "Baukasten.tiled-project"
RICHTUNG = ["rechts", "links", "oben", "unten"]
PUNKTART = ["normal", "tuer", "kamera", "objekt", "sitz", "kiste", "vitrine"]
KLASSEN = [   # (Name, Farbe, nutzbar als, Mitglieder)
    ("Tür", "#ff8c1a", ["object"], [("ziel", "string", "Ziel", "bitte_waehlen"), ("blick", "string", "Richtung", "bitte_waehlen"), ("schluessel", "string", None, "")]),
    ("Startpunkt", "#2ecc40", ["object"], []),
    ("Punkt", "#1e90ff", ["object"], [("art", "string", "Punktart", "normal"), ("blick", "string", "Richtung", "bitte_waehlen")]),
    ("Auslöser", "#b10dc9", ["object"], []),
    ("Kartenpunkt", "#ffdc00", ["object"], []),
    ("Sperrfläche", "#ff4136", ["object"], []),
    ("Zustand", "#7fdbff", ["object"], [("fakt", "string", None, "")]),
    ("Ort", "#aaaaaa", ["map"], [("anzeigename", "string", None, ""), ("draussen", "bool", None, True), ("kartenseite", "string", None, "eigene"), ("musik", "string", None, ""),
                                 ("kaefer", "int", None, 0), ("voegel_min", "int", None, 0), ("voegel_max", "int", None, 0), ("kraeuter", "int", None, 0)]),
]


def projekt_dict(orte=()):
    typen, nr = [], 0
    def neu_id():
        nonlocal nr
        nr += 1
        return nr
    enums = {"Richtung": ["bitte_waehlen"] + RICHTUNG, "Punktart": PUNKTART, "Ziel": ["bitte_waehlen"] + sorted(set(orte))}
    for name, werte in enums.items():
        typen.append({"id": neu_id(), "name": name, "storageType": "string", "type": "enum", "values": werte, "valuesAsFlags": False})
    for name, farbe, nutzbar, mitglieder in KLASSEN:
        typen.append({"id": neu_id(), "name": name, "type": "class", "color": farbe, "drawFill": True, "useAs": nutzbar,
                      "members": [({"name": n, "type": t, "value": v} | ({"propertyType": pt} if pt else {})) for n, t, pt, v in mitglieder]})
    return {"automappingRulesFile": "", "commands": [], "compatibilityVersion": 1100, "extensionsPath": "extensions",
            "folders": ["karten", "kachelsaetze", "vorlagen", "spielinhalte/tiled"], "properties": [], "propertyTypes": typen}


def aktualisiere(ordner, eigene_orte, spiel_orte):
    """Schreibt die Ortsliste ('Ziel') ins Projekt, wenn sie sich geändert hat. True = geändert (Tiled muss neu gestartet werden)."""
    p = Path(ordner) / PROJEKT
    neu = json.dumps(projekt_dict(set(eigene_orte) | set(spiel_orte)), indent=4, ensure_ascii=False) + "\n"
    if p.exists() and p.read_text(encoding="utf-8") == neu:
        return False
    p.write_text(neu, encoding="utf-8", newline="\n")
    return True
