# Darkroom: design

Darkroom replaces Bubba Media Viewer. It is a Windows desktop app, written in C#, for looking at the images ComfyUI just made, reading their prompts, finding old ones by search, and getting rid of the bad ones.

Agreed with the user on 2026-12-03, after several rounds of clickable mockups. Revised the same day to take in the "date folders and content search" pitch from the image-organization session ([pitch-date-folders-and-content-search.md](pitch-date-folders-and-content-search.md)).

## Why rewrite

- The current app (Python/Flask backend + Vue frontend, ~27k lines) is slow and hard for the owner to maintain: they don't know Python or JS well enough to fix it.
- It grew far past what's used: 5 tabs, ~40 shortcuts, NSFW detection, tag browser, cull ratings, sweeps, Discord/Immich sending, saved views, compare.
- The UX is cluttered. **If it isn't easy, it won't get used.** That is the main design rule.

## What the user actually does

- **Main job:** review the batch they just generated.
- **Uses:** the prompt/settings panel, duplicate cleanup, stats.
- **Gets rid of bad images** by pressing Delete as they go. No keep/reject ratings.
- **Marks favorites** while viewing. This is the only manual curation step.
- **Finds old images by search** ("all Bubba images"), not by folder. Hand-picked save folders proved unreliable: only 131 of 257 Bubba images were in `Bubba\`.
- **Wants back from the old app:** copy ComfyUI workflow, show in Explorer, move to folder.

## Principles

1. Opens to your newest render with its prompt beside it. No setup per session.
2. One sort order: newest first. No sort, order, density or filter controls.
3. **Search is how you find things.** Folders are only dates, so there's nothing to keep sorted.
4. Few keys, the same in every view.
5. Everything that touches files is undoable (Ctrl+Z) or goes to the Windows Recycle Bin.
6. **The files stand on their own.** Plain date folders, a plain favorites folder, and prompts already in the PNG. Nothing meaningful lives only in Darkroom's index.
7. No setup that has to be maintained: no character registry, rules file or inbox.
8. Rarely-used things live in their own window under **Tools**, out of the main screen.
9. A feature not in this doc is out of scope until the owner says otherwise.

## Library layout

One library, in the ComfyUI Desktop output folder:

- **Root:** `%LOCALAPPDATA%\Comfy-Desktop\ComfyUI-Shared\output` by default. The owner is moving from StabilityMatrix to ComfyUI Desktop, and this folder was empty on 2026-12-03.
- **New renders:** **Bubba Save Image** saves them to `YYYY-MM\DD\<name>_00001_.png` by default. Its new `folder_layout` input defaults to `date`, and `<name>` is the last part of the workflow's existing `save_prefix`, so existing workflows switch with no edits. The metadata's `save_prefix` records the dated path (for example `2026-12/03/Simple`). Setting `folder_layout = save_prefix` restores the old behaviour. (Done in Bubba Nodes on 2026-12-03, uncommitted in that repo.)
- **Other save nodes** (stock Save Image and the like) don't use the date layout and save wherever their own prefix says. Darkroom still shows those files: under Latest and search like everything else, and in the folder tree as whatever folder they're in.
- **Favorites:** `favorites\YYYY-MM\DD\<name>.png`. The date mirrors the image's original folder, because ComfyUI reuses names like `scene_00001_.png` in every day folder and a flat folder would collide.

Darkroom has a single root. Its folder tree is just the calendar plus `favorites`. First launch and Settings pick or change that one folder; there is no list of several (decided 2026-12-05, see Open questions).

### One-time migration (separate script, not part of Darkroom)

This moves the two existing libraries into the new layout, then the script is retired.

| Source | Images | Size | Notes |
|---|---|---|---|
| `C:\StabilityMatrix\Data\Images\Text2Img` | 4,360 PNG, 6 MP4, 4 JPG | 11 GB | Same drive: moves are instant. 146 files in `.asset_viewer_trash`. |
| `D:\Media\Images\Old Comfy Images` | 2,405 PNG | 4.8 GB | Crosses drives: copy, verify, then delete. Many use A1111 `parameters`. |

Survey taken 2026-12-03. File dates span 2026-01 to 2026-12 and look trustworthy.

- **Date** comes from the file's modified time and becomes `YYYY-MM\DD\`.
- **Name collisions** (about 440 names repeat across folders) are renamed `name (2).png`.
- **Old folder names** (Bubba, Witch, `_Old Characters`…) are **dropped**. Prompt search replaces them.
- **Old viewer trash:** the 146 files in `.asset_viewer_trash` go to the Windows Recycle Bin.
- **Non-PNG files** (MP4, JPG) move by date like everything else. Darkroom v1 ignores the videos.
- **Leftovers** (`.json`, `.sqlite`, `.zip`, `png~`) stay where they are and are listed in the report.
- **Safety:** a dry run first, writing a preview CSV (source to destination) for the owner to review. The real run writes an undo log, and an undo command reverses it. Nothing is overwritten.
- The old `settings.json` paths (`D:\Images\Old Comfy Images`, `C:\Harem Export`) are stale and not migrated.

## Tech

- **C# / .NET 11, WPF**, with the **WPF-UI** library for a Windows 11 look. Chosen because it's the best-documented C# desktop stack (easiest to keep fixing), fast enough for big thumbnail grids, and has native PNG metadata reading.
- Ships as a **single self-contained .exe** (no Python, no browser, no server).
- **Dark theme only.**
- Settings in `%APPDATA%\Darkroom\settings.json`; thumbnail cache and search index (SQLite) under `%LOCALAPPDATA%\Darkroom\`. The index is only a cache and can be deleted and rebuilt from the files at any time.
- Windows only. Images only in v1.

## Screens

### Main window

Three columns.

- **Left: sidebar**, top to bottom:
  - **Latest:** newest from everywhere. This is the default.
  - **Favorites:** the `favorites\` folder, newest first.
  - **Pinned searches:** saved searches that act as "characters", for example Bubba = `bubba OR bernese`. Click one to run it, and each shows a count. Right-click to rename or remove. Shared scenes simply show up under both.
  - **Folders:** the date tree (`2026-12` > `03`), expandable, with image counts.
- **Middle: thumbnail grid**, newest first. Updates live as ComfyUI writes files (a file watcher, no Refresh button). Images that arrived since you last looked get a "new" badge. Favorites show a star. Thumbnail size: Ctrl + mouse wheel, or set it in Settings.
- **Right: info panel** for the selected image. A small preview, the filename, its folder, and one muted line with resolution, size and age. Then **Prompt** (with search matches highlighted), **Negative** and **Settings** (model, seed, steps, cfg, sampler, LoRAs with weights), each with a Copy button. Below that, an **Add to favorites (F)** button. Images with no prompt data say so plainly.
- **Top bar:** app name, the search box, a **Pin** button (saves the current search to Pinned searches), and a **Tools** menu (Duplicates, Stats, Settings).

### Search

- Plain words search the prompt and negative text, and filenames: `goth girl`.
- **OR** between terms: `bubba OR bernese`.
- `model:pony`, `lora:detail`, `seed:12345`.
- `is:fav` (lives in the favorites folder) and `-is:fav`.
- `has:prompt` and `-has:prompt` (has / has no prompt data). Added in phase 6 for Stats' "no prompt data".
- Search scope is the current sidebar selection (Latest = everything).
- Empty results say what to try ("Try fewer words, or OR between them").
- **No tagger.** Searches only use the text stored in the PNG. Revisit only if pinned searches turn out to miss images.

### Favorites

- **F** (or the info panel button) moves the image to `favorites\YYYY-MM\DD\`. **F** again moves it back to `YYYY-MM\DD\`. Both are undoable with Ctrl+Z.
- A toast confirms the move ("Moved to favorites\2026-12\03 · Ctrl+Z to undo").
- Because a favorite is just a folder, it shows up in Explorer and survives without Darkroom. Nothing is written into the file.

### Big view

Opened with Enter or double-click. The image fills the window on a near-black background. The filename and "N of M" sit top-left, and Close (Esc) is top-right. Prev/next buttons sit at the sides. A prompt overlay along the bottom shows the prompt and a one-line settings summary, and **I** toggles it. The same keys work as in the grid, including F and Del.

### Right-click menu (thumbnail)

- Open big view (Enter)
- Copy image (Ctrl+C) · Copy prompt · **Copy ComfyUI workflow** (pastes onto the ComfyUI canvas)
- Add to / remove from favorites (F)
- **Show in Explorer** (opens Explorer with the file selected)
- **Move to…** (M): recent folders first, then **Browse…**. Undoable.
- Recycle (Del). Undoable.

Actions work on the whole selection when several images are selected (Ctrl/Shift-click).

### Tools → Duplicates (own window)

- Scans the library. **Include near matches** checkbox. Scans in the background with a progress bar.
- **Two modes** (segmented toggle):
  - **All groups:** one row per group with small thumbnails. The suggested keeper has a green outline and the rest are dimmed. Click a thumbnail to change the keeper. **Open** jumps to that group in one-at-a-time mode. Footer: **Recycle all suggested (N)**.
  - **One at a time:** "Group X of Y", the group's images large, each tagged Keep or Recycle, with resolution, size and whether it has prompt data. Click to change the keeper. **Enter** keeps one and recycles the rest, **S** skips.
- **Suggested keeper:** favorite first, then has prompt data, then highest resolution, then largest file.
- A running "N recycled · X MB freed" count. The done state reminds you that the Recycle Bin can restore files.
- **Ctrl+Z** in the Duplicates window undoes the last action as a whole: all of a **Recycle all suggested** batch, or one group's Enter (decided 2026-12-05).
- **Near matches are never part of Recycle all suggested.** They can be intentional variations (same seed, different CFG or LoRA weight), so they are only reviewed and recycled one group at a time. Recycle all only touches groups whose images are pixel-for-pixel identical. The near-match strictness defaults to tight (decided 2026-12-05).

### Tools → Stats (own window)

- Range picker: Last 30 days / All time. **Export CSV**.
- Four numbers: images, disk used, busiest day, **no prompt data** (clicking it opens the main grid filtered to those images).
- Renders per day (bar chart).
- Top models and top LoRAs (bar lists).
- Disk use by month (the folders are dates now).

Built 2026-12-05 (phase 6). Decisions made while building, for the owner to confirm:

- **Dates come from each file's modified time** (local time), not from the folder name. That is the date the migration and Bubba Save Image put in the folder name anyway, and it also places files that sit outside the date folders. The index already stores it, so Stats never re-reads files. Creation time isn't used: copies and moves reset it.
- **"No prompt data"** means no positive or negative prompt was found (the index's `has_prompt`, same as the info panel's "no prompt data"). Clicking it closes Stats and runs a new search term, **`-has:prompt`**, in Latest; **`has:prompt`** finds the opposite. The search has no date term, so the grid shows every such image even when the range is Last 30 days (the tooltip says "every image").
- **Last 30 days** = today and the 29 days before it. **All time** runs from the oldest image to today. Days and months with nothing still get an empty slot, so quiet spells show.
- **Busiest day:** most images in a day; a tie goes to the later day.
- **Charts are drawn by hand** (WPF shapes on a Canvas, no chart library): one blue for every bar, a lighter blue on hover with a tooltip giving the exact numbers, faint gridlines at the top value and half of it, labels thinned so they don't collide.
- **Top models / LoRAs: top 10 each.** Names are counted without folder or file extension (`SDXL\pony.safetensors` = `pony`) and ignoring case; an image counts once per LoRA.
- **Export CSV** (a guess at what's useful): one file, one row per day of the picked range, columns `date,images,bytes` (ISO date, plain byte count). No model or month sections.
- Images the background indexing hasn't read yet aren't in the index, so they aren't counted; the window says how many.

### First launch

"Where do your images live?" Shown when no library folder has been chosen yet. The app looks for the ComfyUI Desktop output folder (and ComfyUI/StabilityMatrix outputs) on its own and lists what it found, with path and image count, as choices; one folder is picked, the ComfyUI Desktop output folder first when it exists. **Browse…** opens the Windows folder picker for any other folder. **Start viewing** needs a folder picked, and says so inline. No JSON editing.

### Settings (own window, 4 pages)

- **Folder:** the library folder, with **Change…** (Windows folder picker). Changing it never touches files on disk; the index rebuilds for the new folder.
- **Viewing:** thumbnail size, open to (Latest / last folder), show prompt in big view, check for updates.
- **Duplicates:** near-match strictness slider, prefer keeping images with prompt data.
- **About:** version, thumbnail cache size + Clear, settings file location.

### Packaging and updates

Decided 2026-12-05 (phase 7):

- **One self-contained `Darkroom.exe`** for 64-bit Windows (about 68 MB), built by a publish profile (`win-x64`). It unpacks itself to `%TEMP%\.net\Darkroom\` on the first run of each version and runs from there. This is needed on .NET 11: WPF's DirectWriteForwarder.dll can't load from inside the bundle (the exe died at startup with BadImageFormatException). Later runs reuse the unpacked files. No installer.
- **GitHub repo `bubbafett5611/darkroom`, public, default branch `main`** (renamed from `master`; name and visibility awaiting the owner's confirmation, repo not created yet). Public, because the update check reads releases without a token, and GitHub hides a private repo's releases.
- **Release workflow:** pushing a tag `vX.Y.Z` runs the tests, builds the exe and publishes a GitHub release with it attached and generated notes. The run stops if the tag doesn't match `<Version>` in the csproj. Run by hand from the Actions tab, it only builds the exe as a run artifact.
- **Update check:** once per launch, 5 seconds after the window opens, Darkroom asks GitHub for the newest release (drafts and pre-releases are skipped) and compares its tag with its own version as numbers. A newer one shows **Update available: X.Y.Z** at the bottom of the sidebar, which opens the release page. Nothing is downloaded or installed (a guess: replacing a running exe adds an updater for little gain). Offline or any other failure means no notice and no error. Settings → Viewing → Check for updates turns it off (on by default; takes effect next launch).
- **Versions:** `0.<phase>.x` while building; the first tagged release is `v0.7.0`, a trial run of the workflow and the update check. `1.0.0` comes once the packaged exe has been used for a while.

## Keyboard

| Key | Does |
|---|---|
| Arrows | Move selection (grid) / prev-next (big view) |
| Enter / double-click | Big view |
| Esc | Close big view / menu |
| Del | Recycle selection |
| F | Favorite / unfavorite (moves the file) |
| Ctrl+C | Copy image |
| Ctrl+Z | Undo last recycle, move or favorite |
| M | Move to… |
| I | Toggle prompt overlay (big view) |
| Ctrl+F | Search |
| Ctrl + wheel | Thumbnail size |
| Duplicates: Enter / S | Keep suggested, recycle rest / skip |

## Metadata

- **ComfyUI PNGs:** `prompt` (API-format graph) and `workflow` (UI graph) text chunks. Prompt, negative, model, seed, steps, cfg, sampler and LoRAs are pulled from the `prompt` graph by walking back from the sampler node. **Copy ComfyUI workflow** copies the `workflow` chunk as-is.
- **A1111-style PNGs:** the `parameters` text chunk. These are common in the old library, so this is a v1 requirement.
- **Bubba Nodes metadata** (if present) is read the same way the current app reads it.
- Reference implementation to port: [backend/services/asset_viewer_metadata.py](../backend/services/asset_viewer_metadata.py) and [backend/services/copy_formats.py](../backend/services/copy_formats.py).
- Extracted fields are cached in the SQLite index so search and stats don't re-read files. The index is never the only copy of anything.

## Cut from the old app

Tabs, tag browser, NSFW detection/blur and the WD tagger, keep/reject cull ratings, XY sweep grid, Send to Discord/Immich, saved views (pinned searches replace them), compare slider, slideshow (the big view replaces it), sort/order/density/filter controls, custom `.asset_viewer_trash` (the Recycle Bin replaces it), permanent delete, upload, metadata repair, JSON exports, ~30 of the shortcuts. Also gone: per-character save folders and the old folder names.

None of these come back unless the owner asks.

## Build order

0. **Migration script** (separate, run once): dry run with a preview CSV, then the real run with an undo log. Can be built and run before Darkroom exists. The ComfyUI side is already switched (Bubba Save Image `folder_layout = date`).
1. **Core:** main window, date tree, grid with thumbnail cache, info panel with metadata parsing (ComfyUI + A1111), file watcher, Recycle Bin delete with undo. Usable on its own.
2. **Search, pinned searches and favorites.**
3. **Big view and right-click menu**, including copy workflow, show in Explorer, move to, multi-select.
4. **First launch and Settings.**
5. **Duplicates** (perceptual hash for near matches).
6. **Stats.**
7. **Packaging:** single-file exe, GitHub release workflow, update check. See [Packaging and updates](#packaging-and-updates).

## Open questions

- ~~One library folder or several?~~ Decided 2026-12-05: one. First launch and Settings had assumed several (checkboxes, Add/Remove), which contradicted "single root" above. The code assumes one root everywhere (index, watcher, favorites, folder tree, Move to), and several would have roughly doubled phase 4.
- ~~New repo or branch?~~ Decided 2026-12-03: its own repo at `F:\Dev\Apps\darkroom`, so the old app keeps working. The target moved from .NET 9 (out of support since Nov 2026) to .NET 11 at the owner's choice.