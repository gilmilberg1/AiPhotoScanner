# PhotoSearch • Family
Base: photosearch-1.1 @ 97284e0. Work on gpt/family. Read AGENTS.md and PROGRESS.md first.
1. Store one optional self ID and one directed relationship per pair of named person IDs in local Android preferences. Resolve reverse labels on read. Reject impossible generation loops. No name-based matching.
2. Add People / Family picker, generation layout, glowing links, highlight direct relatives, separate unlinked people. Preserve People and photo navigation.
3. Hold and release for self/relationship actions. Hold and drag onto another bubble for the same explicit relationship editor. Allow change, cancellation and removal. No writes on drop alone.
4. Test persistence, inverse direction, invalid edits, layout, tap/hold/drop and render with synthetic fixtures. Review screenshots with Gil before release.
Out of scope: search by family, inferred kinship, face engine changes, signing, publishing. Claude owns merging and release.
