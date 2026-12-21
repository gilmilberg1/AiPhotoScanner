# Notes for any agent working on PhotoSearch

Read this first. Another agent (Claude) also works on this repo, and the owner (gil)
must never be asked to handle keys, secrets or uninstalls.

## What this is
PhotoSearch ("חיפוש תמונות"): an offline Android app that searches the phone's
gallery in Hebrew. Flutter UI + Kotlin native code. Package `local.photosearch.app`.
Dark-only, RTL Hebrew UI. Owner's phone: Redmi 13C (arm64, modest CPU), so keep it light.

- Search: Apple MobileCLIP-S0 (ONNX) image/text embeddings. Hebrew query is translated
  on-device (Google ML Kit) after a local Hebrew dictionary (`lib/src/hebrew_dictionary.dart`,
  built by `tool/dictionary/build.py` from `words.txt`).
- Faces: InsightFace MobileFaceNet (`face.onnx`), on-device people grouping with
  "is this X?" confirmations. Faces are never pre-marked for deletion.
- Also: cleanup suggestions (duplicates, blurry, screenshots, WhatsApp), video search,
  learning from "not this" corrections, memories/stories, time and place search.

## Where the code is
- **Working branch: `photosearch-1.1`.** `main` is an old version; do not use it as a base.
- Make your own branch from `photosearch-1.1` (e.g. `gpt/<topic>`). Do not push to
  `photosearch-1.1` directly: every push there triggers a build.
- Flutter: `lib/src/`. `shell.dart` holds the bottom bar (`GlassNavBar`, tabs right to left:
  Photos, Search, People, Cleanup) and the tabs. The Photos screen, which follows the owner's
  own design: `photos_tab.dart` (title, time ribbon), `memories.dart` (the two memory bubbles),
  `collage.dart` (days as photo groups), `obsidian.dart` (colours, glass bubbles, flow line,
  day names, line icons), `pebble_shapes.dart` (bubble outlines traced from his design).
  Other screens: `search*.dart`, `cleanup*.dart`, `people*.dart`, `viewer.dart`, `glass.dart`.
- Fonts in `assets/fonts/` (Heebo; Gveret Levin for handwritten day names, which draws digits
  like letters, so digits use Heebo). Licences in `assets/licenses/`.
- Kotlin: `android/app/src/main/kotlin/local/photosearch/app/` (scanning, models, faces, index).
- Screen tests that render screenshots: `test_screens/`
  (`python3 tool/screen_images.py build/screen_images`, then
  `flutter test test_screens/screens_test.dart --update-goldens`; output in `test_screens/out/`).

## Models (not in git, too big)
`bash tool/fetch_models.sh` downloads them into `android/app/src/main/assets/models/`.
CI then checks and shrinks them (`tool/check_model.py`, `tool/check_faces.py`,
`tool/shrink_models.py`): text model int8, vision fp16, arm64 only. Changing a model means
the owner's whole gallery gets rescanned, so avoid it unless asked.

## Build locally
```
bash tool/fetch_models.sh
python tool/shrink_models.py        # optional, matches the released APK
flutter pub get && flutter analyze && flutter test
flutter build apk --release --target-platform android-arm64
```
A local build is for testing only. Don't give it to the owner as an update (see signing).

## Signing and releases (important)
- The app's permanent signing key is NOT in this repo (the repo is public) and must never be
  added to it, to secrets, or to any file here.
- An APK signed with any other key will not install over the owner's app; he would have to
  uninstall and rescan everything. That is what broke things last time.
- Release flow: pushing to `photosearch-1.1` makes CI (`build.yml`) build a **draft** release.
  Claude signs that draft with the permanent key outside GitHub (`tool/sign_release.sh`) and
  commits only the signature diff to `release-signatures/`; `publish.yml` then verifies the
  certificate and publishes it. Download link for the owner:
  https://github.com/gilmilberg1/AiPhotoScanner/releases/latest/download/PhotoSearch.apk
- So: when your work is ready, tell the owner. Claude merges it into `photosearch-1.1` and
  publishes the signed build. Don't create releases yourself.

## Owner's standing wishes
- Talk to him in Hebrew. Never draw a cross in any art.
- UI work: show him screenshots next to his design (comparison) **before** building/publishing.
- He wants things automatic: no steps for him with keys, secrets, env vars or settings.
- Kids' photos and faces are never pre-selected for deletion; deletion always goes through
  Android's own confirm dialog.
- No cross shapes in icons either: no X (close, clear, cancel) and no plus (add, person_add,
  playlist_add, bookmark_add, add_photo_alternate, create_new_folder…). Use arrows, words or
  other icons.
- **No peek.** Long-press on a photo means select, and dragging extends the selection. Holding a
  photo must not enlarge it or show a preview overlay. The owner removed the peek on Dec 20 and
  again on Dec 21 (after a branch brought it back). Do not add it again.
- Day headings in the Photos tab stay clean (the design he approved). Per-day tools appear only
  while selecting, or on a folded day.
- Family tree, folded: only the nuclear family of the person in the middle (partner and children,
  or parents and siblings when there are none). Children sit under their own parents.
- No double-tap on photo tiles in grids: it makes every tap that opens a photo wait for a
  possible second tap. Favorites stay on the heart in the selection bar and the viewer (owner, Dec 21).
