# Title: mod version line above MOMI (feat/title-version, ac66c7b), 2026-12-09

Lab 8, game a only (the title needs no second player). Mod from the branch, `tools/deploy.sh` without `--ext`, `gmlcheck.sh` green.
Photos in `docs/title-version/` (whole picture at half size, `-ecke` = lower-left corner enlarged).

| Case | Result | Photo |
|---|---|---|
| V1 debug tools, own title picture on | PASS: from the bottom: game version, "tools", "MOMI v0.18.0", "Mistria Together v5.5.2"; same font, colour and left edge, row spacing 12 like the others, no overlap | `v1-debug-tools-eigener-titel*.png` |
| V2 "Custom title screen" off (game's own title) | PASS: same four rows | `v2-debug-tools-titelbild-aus*.png` |
| V3 started without `--debug-tools` | PASS: from the bottom: game version, "MOMI v0.18.0", "Mistria Together v5.5.2", no gap | `v3-ohne-debug-werkzeuge*.png` |
| V4 Continue, then Return to Main Menu | PASS: one line only, corner crop identical to V1; mod log has no "version line not shown" | `v4-zurueck-zum-titel*.png` |
| V5 Co-op popup, Settings, Load Game | PASS: pages behave as before; the version line is covered by the pages and the Esc hint exactly like MOMI's line, visible again after Esc | `v5-*.png` |

No defect found in `mt_title_version`; nothing changed in the code.

Not covered: Windows, other resolutions (720p/1440p), a title with 0 saves (five buttons), the line on top of a bright title picture.
Lab 8 was restored from `backup-tver` (diff empty), no processes left.
