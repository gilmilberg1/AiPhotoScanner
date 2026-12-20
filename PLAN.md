# Family tree • gpt/family-tree from photosearch-1.1 b41e0ed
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
