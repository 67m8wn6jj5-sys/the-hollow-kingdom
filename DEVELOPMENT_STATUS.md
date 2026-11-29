# Development status

## 2026-11-29

- Reviewed DEVELOPMENT.md and compared development with main: before this run the branches had diverged (development three commits ahead, one behind). Do not merge or overwrite main without reviewing its unique commit.
- Commit `0b468770579092e49e04d7079f9ed15384ff4e88` guards the journal keyboard shortcut against browser modifier shortcuts, composition, editable controls and other open dialogs. Plain I still opens the journal. Save schema unchanged.
- Verified the source change was committed through GitHub. Browser regression and physical iPhone testing were not performed this run.
- Next: inspect main-only change, review the original art comparison and improve visible landmarks and combat readability; run browser regressions including Ctrl/Command+I and plain I, then visually guided touch-only playthrough. Keep main and Pages untouched until review and player approval.

- Combat readability: commit `d2049887745c10eac74e0195ba6881e3b47000b5` increases enemy windup fill contrast and adds a dark under-stroke beneath the warning outline. Attack geometry, timing and saves unchanged. Re-fetched committed source and verified the change; no browser or device test performed. Next: visually check warnings on grass and crypt stone, inspect main-only change and improve landmark silhouettes. Main remains untouched.

- Ashwick landmark: commit `692127b881ec7864f634d8140632f425a2bae3eb` adds an original pixel-drawn broken stone arch near the eastern road, with masonry highlights and fractured caps. Backdrop only; collision and saves unchanged. Re-fetched source and verified the addition. Browser visual and physical iPhone checks remain pending; next verify silhouette and sign overlap at actual canvas scale, then review main-only change and continue cohesive landmark pass. Main untouched.

- Chapel visual identity: commit `e302c2127f9c8da4f2a739d0edeb7532075fb9d6` adds four original weathered floor mosaics flanking the central aisle. Rendering only; no collision or save changes. Re-fetched committed source and confirmed addition; browser and physical iPhone tests not run. Main comparison reported one main-only commit but no changed files; no merge attempted. Next: inspect actual main commit metadata, review chapel and village at canvas scale, and validate touch-only route before release.

- Forge art: commit `62d41fd59569a3050e9621bda99b1b149858884d` adds original recessed iron vents with masonry trim and warm metal accents to the forge backdrop. Rendering only; no collision, timing or save changes. Re-fetched source and compared against intended replacement: exact match. Browser and physical iPhone testing not performed. Next: prioritize a browser visual review of the accumulated art changes and touch-only route; do not publish without approval.

- Interaction readability: commit `bd6c1381d0cdfd3019a6e2a88f361eb67211190e` repositions the USE cue below the hero when it would overlap the HUD and clamps it horizontally within the canvas. Exhaustively checked the placement arithmetic for all 98,945 integer coordinate pairs on the 384×256 canvas including boundaries; re-fetched committed source and verified exact match. No gameplay or save changes. Browser visual review and physical iPhone playthrough remain pending; prioritize obtaining actual browser screenshots and validating prompt visibility near doors and the keeper, then continue art overhaul. Main untouched.
