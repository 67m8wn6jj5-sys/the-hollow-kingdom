# Development status

## 2026-11-29

- Reviewed DEVELOPMENT.md and compared development with main: before this run the branches had diverged (development three commits ahead, one behind). Do not merge or overwrite main without reviewing its unique commit.
- Commit `0b468770579092e49e04d7079f9ed15384ff4e88` guards the journal keyboard shortcut against browser modifier shortcuts, composition, editable controls and other open dialogs. Plain I still opens the journal. Save schema unchanged.
- Verified the source change was committed through GitHub. Browser regression and physical iPhone testing were not performed this run.
- Next: inspect main-only change, review the original art comparison and improve visible landmarks and combat readability; run browser regressions including Ctrl/Command+I and plain I, then visually guided touch-only playthrough. Keep main and Pages untouched until review and player approval.

- Combat readability: commit `d2049887745c10eac74e0195ba6881e3b47000b5` increases enemy windup fill contrast and adds a dark under-stroke beneath the warning outline. Attack geometry, timing and saves unchanged. Re-fetched committed source and verified the change; no browser or device test performed. Next: visually check warnings on grass and crypt stone, inspect main-only change and improve landmark silhouettes. Main remains untouched.
