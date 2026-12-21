# Decisions that stand (read before any branch)
- No peek: long-press = select + drag, nothing enlarges while holding (owner, Dec 20 and Dec 21).
- No cross-shaped icons (no X, no plus). Day headings stay clean outside selection.
- No double-tap on grid tiles: a tap opens the photo at once (owner, Dec 21).
- See "Owner's standing wishes" in AGENTS.md.

# Gold flow • gpt/gold-flow from photosearch-1.1 1795a25
1. Separate genealogy focus from light animation. Keep idle threads faint and still.
2. Reproduce approved five-second preview with four moving gold pulses and arrival glows.
3. Check timing, ordinary taps, camera and family gestures, compare synthetic screens. Push only the feature branch for Claude.

# Self tap • gpt/self-tap from photosearch-1.1 6873027
1. Reproduce identical overview and explicit self layouts with synthetic data.
2. Focus on partner and children on explicit self selection, preserve gold highlight and allow return to overview.
3. Verify re-tap, focus switching, overview, shared album and existing gestures. Claude handles integration and release.

# נשיא הדור • gpt/nasi-hador from photosearch-1.1 @ 3f3d8dc
1. Long press to assign, change or clear a single local designation. Keep family.v1 unchanged and separate.
2. Fixed portrait with double gold frame. Portrait sends a wave, title opens album. Draw light paths to visible people behind the map, accounting for zoom and pan. Highlight the focused person.
3. Exercise persistence, change of focus, new people and existing albums. Capture calm and illuminated screenshots with synthetic data. No signing or merge.

## Verification for Claude
- Local pref family.nasi.v1 stores one existing PersonInfo ID. A missing ID yields the ordinary tree. Long press a named person in כולם to assign. Long press the fixed portrait to remove. Tapping the caption opens PersonPage.
- No kinship links are added by the rays. Each visible bubble gets a ray from the fixed portrait. Folded branches receive their rays on expansion. Reduced motion uses static illumination.
- With MOCKUP_NAMES=1 and SCREEN_IMAGES pointing to synthetic test fixtures run flutter test --concurrency=1 test_screens/screens_test.dart test --update-goldens. Inspect 09-family, 09-nasi-wave and 09-family-focus.
- Pending device checks on Redmi: restart after assignment, actual gesture feel, battery and animation smoothness on a large tree. No device build here.

## Previous iteration • gpt/family-tree from photosearch-1.1 b41e0ed
1. Keep family.v1 IDs. Derive safe kinship at read time. Confirm shared parents and children individually, persist refusals.
2. Compact focus-relative generations, expandable branches, free camera, long-press linking and return to self.
3. Colored curves. Pink heart at partner midpoint and purple at child fork. Hit-test real paths to open shared photos.
4. Test graph, interactions, screenshots with synthetic fixtures. Claude handles merge and signing per AGENTS.md.

## How to verify
- Run flutter test --concurrency=1 test. For synthetic screenshots set MOCKUP_NAMES=1 and SCREEN_IMAGES to your fixture directory and run flutter test test_screens/screens_test.dart --update-goldens. Check 09-family and 09-family-focus.
- On Android load a saved tree. Add a sibling then a mother in either order, approve one link, decline another, restart. Ensure the saved decisions hold. The suggestions button also covers existing trees.
- Link a partner, confirm one shared child and leave another unconfirmed. Check pink heart opens partner intersection, shared path offers a pair and the unconfirmed child stays on a single parent's line.
- Pinch, pan, recenter, expand, change focus, return to self. Check many siblings, long names and large system font on the Redmi.
- Derived relations are computed from confirmed links. Person IDs remain the existing face group IDs. No face-model changes, no migrations for merged IDs. All UI and logic live in Flutter.
