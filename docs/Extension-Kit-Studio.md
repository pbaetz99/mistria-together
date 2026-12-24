[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

**Extension Kit:** [Overview](Extension-Kit.md) · **Studio** · [Reference](Extension-Kit-Reference.md)

# Extension Kit: Studio

The **Mistria Together Studio** is the kit's editor in your web browser. It runs on your own PC and uses the same checks as the numbered helper files.

> **Status: Partly.** This is an experimental first version, made for the older 5.5. It is **not part of the 1.0 beta**, there is no download for it at the moment, and it has not been checked with beta13. The page is in German, like the rest of the kit. A full builder is an idea, not a decision, see [Roadmap](Roadmap.md#ideas-not-decided).

## Start the Studio

In the kit folder, run:

```
python werkzeuge/baukasten.py studio <work folder>
```

for example `python werkzeuge/baukasten.py studio Meine-Erweiterung`.

- The Studio opens your browser by itself and prints its address, for example `http://127.0.0.1:<port>/`.
- Options: `--port <number>` picks a fixed port (default: any free one), `--ohne-browser` does not open the browser.
- Stop it with **Ctrl+C** in the terminal.

## What the page offers

| Section | What you can do |
|---|---|
| **Paketinhalt** (package contents) | See your places (maps), the number of dialogue files and scene files. **Arbeitsordner prüfen** runs the full check and shows the report. |
| **Baustein anlegen** (create a building block) | Pick a kind and an id (lowercase a-z, 0-9, `_`, up to 24 characters). Kinds: villager, item, quest, dialogue, scene, letter, outdoor place, indoor place. The id gets your prefix automatically. |
| **Quelldateien bearbeiten** (edit source files) | Open the package description, the tables, dialogues and scene scripts. **Speichern und prüfen** saves the file and shows the check results right away. |
| **Paket bauen** (build) | **Paket bauen** builds the package into `_bau/paket`. **Weitergabe-ZIP erstellen** builds the checked `.zip` for your partner, with a download link on the page. |

## Safe editing

- If you changed the same file outside the Studio in the meantime, the Studio does not overwrite it. Your draft stays in the form. Reload the file, then merge both changes.
- Files are saved in one step, so a crash does not leave half a file.
- Generated files (`_bau`, `_weitergabe`, pulled game content, backups) and files outside your work folder cannot be opened in the editor. Links are not followed.
- Files must be UTF-8. Very large files are refused; open them in your text editor.
- If an export fails, the last good `.zip` stays available.

## Security

- The Studio listens only on your own PC (`127.0.0.1`), never on your network.
- Every action needs a random token that only the page knows, so other websites cannot trigger it.
- It does not access the internet.

## Maps stay in Tiled

The Studio does not draw maps. Use `0-Tiled-oeffnen` to open your project in Tiled. The Studio lists the maps and checks them.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
