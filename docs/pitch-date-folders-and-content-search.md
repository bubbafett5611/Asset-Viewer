# Pitch: date folders for saving, search for finding

## The problem

Generated images are organized by save folder (`Bubba\`, `Goth\`, `Random\`…). The folder is set by hand in each ComfyUI workflow, and it often goes unchanged when the subject changes. The folder names are now unreliable:

- 257 images have Bubba's species tag in the prompt. Only 131 of them are in `Bubba\`. The rest are spread across Chow Chow, Random, CompareModels and others.
- Calypso images were saved with the prefix `Random/Simple` and moved by hand later.
- `Random\` holds 1,380 of 4,378 images.

We tried designing automatic sorting by character (prompt rules, a Character node, tagger matching). Each version moves the remembering somewhere else, and anything it misses piles up in an "inbox" that needs manual sorting. They also struggle with shared scenes (two characters in one image) and with natural-language models (Krea 2, Anima) that don't use booru tags.

## The idea

**Stop sorting at save time. Save by date, and find images by searching what they contain.**

- **Saving (ComfyUI side, not this app):** every image goes to `YYYY-MM\DD\<scene>_00001_.png`. There's nothing to choose, so it can't be wrong, and there's no unsorted pile.
- **Finding (this app):** search by prompt, model, LoRA and the tags the WD tagger sees in the image. "All Bubba images" becomes a search, not a folder.
- **Curating:** the only manual act is marking a favorite or keeper while already looking at the image.

## What the viewer already has

From the README and `backend/services/asset_query.py`:

- Search syntax: `prompt:`, `model:`, `lora:`, `seed:` and others.
- `is:fav`, and cull mode with `is:keep` / `is:reject`.
- Saved views.
- Folder moves with undo, and safe delete.
- A WD tagger pass for NSFW detection.

Most of the finding side exists. The pitch is mainly about making it the *primary* way to navigate, not a side feature next to folder browsing.

## Proposed viewer changes

1. **Content-tag search (`tag:`).** Search the full WD tagger output, not only the prompt. That works the same for booru prompts and natural-language prompts, and for images with no prompt metadata. The tagger already runs for NSFW detection, so store its full tag list instead of only what the rating needs. Backfill existing images with the same scan.
2. **Saved views as "characters".** For example, Bubba = `tag:bernese_mountain_dog` (plus anything that sharpens it). They're optional: a view that misses some images costs nothing, unlike a folder that holds the wrong ones. Shared scenes simply show up in both views. This needs OR or multi-value queries if they aren't supported yet.
3. **Date-first library as the default view.** All media, newest first, across every folder. Folder browsing stays, but as the secondary view.
4. **Favorites and keeps that survive without the viewer.** If ratings and favorites live only in the viewer's index, also write them into the file's metadata, or copy favorites into a plain `favorites\` folder, so curation isn't lost if the app or index changes.
5. **One-time migration to date folders.** Move the existing library into `YYYY-MM\DD\` by file date, with a preview list and undo using the existing move machinery. Leave the old folder names in a metadata field so the history isn't lost.

## Constraints

- **The files must stay usable without the viewer.** Plain date folders, and everything meaningful (prompt, model, tags, favorites) stored in the PNG metadata. The viewer is the best way to search, not the only place the information lives.
- **No setup that has to be maintained to keep the library correct.** No character registry, rules file or inbox.

## Open questions for the viewer session

- Where should the full tag list live? ComfyUI could write it into `bubba_metadata` at save time (owned by `bubba_nodes`), the viewer could store it in its index, or both.
- Are ratings and favorites currently stored only in `asset_index.sqlite`?
- Does the query language support OR (`tag:a OR tag:b`) for saved views?
- Should date-first be a new default view or replace the folder tree?
