# COTW Overlay - theHunter: Call of the Wild

A small, unofficial fan-made overlay for *theHunter: Call of the Wild* (Windows 10/11). Français : voir [LISEZMOI.md](LISEZMOI.md).

- **Potential**: under an animal's card (binoculars), shows the odds that it is bronze / silver / gold / diamond, computed from the score range shown on the card.
- **Tracker**: a strip of animal icons at the top of the screen tinted by your best medal per species, with a percentage counter, reserve highlighting and a challenge mode.

It does not modify the game, does not read the game's memory and does not inject anything into the game process.

## What is in this repository (full source)

| File | Role |
|---|---|
| `suivi.ps1` | Tracker program (PowerShell + WinForms/GDI+). Reads the save file, draws the strip and the settings window. |
| `potentiel.ps1` | Potential program (PowerShell). Captures small screen regions, reads them with Windows' built-in OCR and shows the potential box. |
| `suivi.json` | Species list: names, classes, save-file hashes, score thresholds, reserve contents. |
| `especes.json`, `especes_en.json`, `great_one.json` | Data for the potential box (score thresholds per species, English names, species that have a Great One). |
| `Lanceur.cs` | Optional launcher, ~50 lines of C#. Extracts the files above to `%LOCALAPPDATA%\COTWOverlay` and starts the two scripts with `powershell.exe` (a mutex prevents running two copies). |
| `Creer_exe.bat` | Builds `COTW_Overlay.exe` from `Lanceur.cs` + the files above, using the C# compiler that ships with Windows. |
| `LancerTout.bat` / `Arreter.bat` | Run / stop the two scripts directly from the source folder (no exe). |
| `cotw.ico` | Icon. |
| `icones/` | Animal icons (not included, see below). |

There is **no hidden binary**: everything that runs is the text in this repository. The only compiled file is the exe you build yourself.

## Build instructions

Requirements: Windows 10 or 11. Nothing to install: the build uses `csc.exe` from the .NET Framework 4.x already present in Windows (`%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe`).

1. Download or clone this repository into a normal folder (for example `C:\Users\<you>\Downloads\COTW_Overlay`).
2. *(Optional)* Put the animal icons (PNG) in `icones\`, see `icones\LISEZMOI.txt`. Without icons the overlay shows animal names.
3. Double-click `Creer_exe.bat`. It writes a response file with the list of resources (`suivi.ps1`, `potentiel.ps1`, the JSON files, `cotw.ico` and `icones\*.png`) and runs:
   `csc.exe /target:winexe /out:COTW_Overlay.exe /win32icon:cotw.ico /resource:... Lanceur.cs`
4. `COTW_Overlay.exe` is created in the same folder.

To run **without building the exe**, double-click `LancerTout.bat` (stop with `Arreter.bat`). The settings window opens and its **Quit** button stops everything.

The exe is not code-signed, so Windows SmartScreen or an antivirus may warn on first run. The exe is only a launcher: you can read exactly what it does in `Lanceur.cs`.

## What the program does and does not do (for reviewers)

- **Network**: none. The scripts contain no web request, socket or download code.
- **Files read**: the player's own save files in `Documents\Avalanche Studios\COTW\Saves\<id>\` (`hunting_log_adf` for trophies, `animal_population_N` for the animals of each reserve), opened **read-only**. The game's files are never written.
- **Files written**: only inside the overlay's own folder: settings (`suivi_reglages.json`), logs (`suivi_log.txt`, `recolte_log.txt`, `ocr_ligne_log.txt`), small state files (`*_ecran.txt`, `potentiel_actif.txt`), and `debug\*.png` (small crops of the screen saved when a reading fails, to help bug reports).
- **Screen capture**: `System.Drawing.Graphics.CopyFromScreen` on a few small regions where the game shows the animal's name and score, only while the game window is in the foreground. Text is read with Windows' built-in OCR (`Windows.Media.Ocr`) and a digit-shape matcher. Nothing is sent anywhere.
- **Keyboard / mouse**: `GetAsyncKeyState` is used in two places only, and no key is recorded or stored.
  - `potentiel.ps1`: Enter, H, Y and Escape, only while the harvest (trophy) screen is open, to know whether the player confirmed or closed it.
  - `suivi.ps1`: the state of the left mouse button, to detect a click on the overlay's own settings button.
- **Windows API calls** (declared with `Add-Type` / `DllImport` in the two scripts): `user32` (window position and foreground window, key/button state), `gdi32` and `dwmapi` (drawing and window composition for the click-through overlay).
- **Embedded images**: two small PNG images (a stag icon and a Great One logo) are embedded as base64 text in `suivi.ps1` and `potentiel.ps1`.
- **Processes**: `Lanceur.cs` starts `powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File <script>` for each script. `suivi.ps1` uses `Get-CimInstance Win32_Process` once to stop an older copy of `potentiel.ps1` if one is still running.
- **Persistence**: none (no registry key, startup entry or scheduled task).

## Limits

- The potential assumes the trophy score is uniform over the range shown on the card.
- Tested at 1920x1080 only; other 16:9 resolutions are scaled automatically but untested. Ultra-wide and 16:10 are not supported.
- The game must run in borderless / windowed fullscreen, and the OCR language of the game's language must be installed in Windows.
- Reserves 5, 7, 15 and 18 have no name yet in `noms_reserves` (`suivi.json`).

## Credits and notes

Unofficial fan-made tool, not affiliated with Avalanche Studios or Expansive Worlds. "theHunter: Call of the Wild" and its trademarks belong to their owners. Animal icons come from the community wiki and belong to their respective owners.
