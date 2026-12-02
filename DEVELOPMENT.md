# Development notes

## Project-wide direction — gameplay first (owner direction, November 29, 2026)

**The goal of this entire project is a genuinely fun, polished Zelda-like action adventure, not preservation of the current prototype or completion of a checklist.** The owner explicitly considers the existing build unfun and does not need its saved games or gameplay preserved. This direction supersedes earlier notes that prioritize backward-compatible saves or a separate preview; neither should block redesign. Keep version history, but feel free to replace systems, maps, art, encounters, progression and save formats when doing so improves the experience. Do not delete repository history or unrelated resources. 

- Prioritize a satisfying moment-to-moment loop: responsive mobile movement and combat, readable enemy tells, distinct enemy behaviors, meaningful risk/reward and satisfying feedback.
- Build exploration around discovery, secrets, interesting puzzles, memorable landmarks, shortcuts and rewards that change how the player plays. Avoid repetitive filler and empty walking.
- Use original, cohesive visual and audio design to improve readability, atmosphere and feel. Use the Solarus and Zelda references for design study, not copying restricted assets.
- Focus on a short, polished vertical slice before expanding content. Play through with ordinary inputs, identify the biggest source of boredom or frustration, improve it, and test again. Prefer substantial gameplay gains over isolated cosmetic tweaks.
- Passing automated tests is necessary for stability but is not evidence of fun. Record actual playthrough evidence, pacing, control quality, known weaknesses and player feedback. Do not claim real-device testing or player approval without evidence.
- The owner’s judgment of fun is the final quality gate. Do not declare the project complete merely because a milestone, workflow or test suite passes. Deliver playable iterations for feedback; preview infrastructure and legacy save compatibility are optional, not primary goals. Release changes should still be tested before publication.

## Drowned Chapel and opening pass

- The opening objective stays on the keeper until the player speaks to him. The keeper introduces the Ember and gives a dodge-and-counter hint. Dialogue wraps at the canvas edge.
- The broken road above the Weeping Wood leads to the Drowned Chapel. Its votive restores health and permanently grants one heart. The chapel, masonry, water, altar and bell phrases are original procedural assets.
- Strike checks stop at solid tiles. The directional buttons use text glyphs, and touch layouts account for portrait target height and landscape safe areas.
- Saves retain the original storage key and room indices. Existing saves start with the original five-heart maximum, and the chapel upgrade persists across reloads and refuge retries.

Release validation requires fresh and returning save playthroughs, final arena feedback review, and touchscreen testing in portrait and landscape. Physical iPhone testing is still pending.

The Chromium input-only playthrough went from Ashwick to the chapter victory with the chapel detour and verified the sixth heart after reloading. The shared Chrome session also verified movement, roll, and the keeper interaction visually.

## Bell puzzle and combat feedback

- The chapel altar gives a clue to ring the small bell before the great bell. Each bell has a distinct silhouette and pitch, and the altar ignites when the sequence is correct.
- Enemy gait follows movement, facing locks during attack wind-ups, and the impact arc shows the reach of the active strike.
- The input-only regression checks that the altar stays sealed when the great bell is rung first and that the reward persists after the correct sequence and a reload.

## Touch controls

The D-pad captures one thumb and tracks slides into adjacent directions, including diagonals. Movement and action pointers are held independently, and focus loss clears their state. The playthrough and browser checks passed in Chromium. Two simultaneous browser touch points sustained movement during a strike in both a 393 × 852 portrait viewport and an 852 × 393 landscape viewport.

## Pursuit and crypt presentation

Wolves and shades can follow the walkable tiles around obstructions. Enemy wind-ups require a clear line to the hero, and the chapter boss has a named arena health bar. The crypt's original floor insignia, banners and candles mark the arena entrance. Local Chromium checks confirmed a wolf routes around a boulder and the chapter remains beatable through normal input after the pursuit change.

## Ashen Forge

The crypt's north passage leads to a working refuge and a guarded forge. Defeating the smith and his shades unlocks Ashsteel, a permanent equipment upgrade that extends sword reach without changing damage. The forge has its own score phrase, ember effects, hammer-wielding guard, and return path. The input-only route now checks the forge trial and saves the weapon across a reload before the Warden encounter.

The WebKit pointer-capture correction passed the Chromium and mobile WebKit workflow on the preceding revision. A dedicated Chromium check also sustained movement while striking with a second touch point in portrait and landscape. Those checks use browser emulation.

The landscape screenshot review revealed the footer was partly offscreen. The mobile layout now reserves room for the entire footer, and browser QA checks both its controls and the combat controls. The initial canvas frame is drawn synchronously so startup visibility does not depend on when WebKit schedules its first animation frame.

The crypt screenshot also showed a shade spawning inside a stone tile. Its spawn moved into the adjacent aisle while keeping its existing save ID. Chromium playthroughs verify that it can participate in the crypt encounter.

## The Last Ember returns to Ashwick

Defeating the Bell Warden exposes the Ember at the altar. The player carries it back to the keeper, where the village windows light up and the chapter ends. The carried Ember and completion are saved independently of the existing Warden victory flag, so players with older victory saves can still claim the Ember and finish the return. The browser playthrough now covers both events and reloads during and after the return.

Reloads now restore the entrance the player used to enter the current room. Existing saves without an entrance keep their original spawn behavior. The chapter playthrough verifies that leaving the crypt and reloading in the woods resumes at the east entrance before the player crosses back to Ashwick.

## Chapter I v0.4 release verification

The complete chapter was played through with browser touch events in a 393 × 852 mobile Chromium viewport. The route covered the chapel puzzle, forge trial, simultaneous move and strike input, Warden dodges, and the saved return to Ashwick. Desktop Chromium and iPhone-sized WebKit also passed the draft workflow. Touchscreen results use browser emulation. Physical iPhone timing and performance were not measured.

## Quality redesign and acceptance gate

The v0.4 candidate relied on uniform scenery, instantaneous sword hits, a two-interaction ward and dead-end optional branches. The redesign prioritizes recognizable landmarks, attack timing and spatial commitment, reusable puzzle clues, and a shortcut that makes the optional forge change the route. The field journal preserves known clues and shows earned equipment. Existing save fields still represent cleared wards and completed chapel puzzles.

Pinned technical references for this pass:

- [Mystery of Solarus DX](https://gitlab.com/solarus-games/games/zsdx/-/tree/e904d7904d74a97a50992b1340431d5d8f341d69). Compare village landmarks, gaps between attack opportunities, and visually distinct dungeon machinery.
- [Solarus engine](https://gitlab.com/solarus-games/solarus/-/tree/4339fd05b242a51d8cdc0ba562adbb5e2a7017cc). Compare the separation of entity movement, collision, state, and presentation.
- [Children of Solarus](https://gitlab.com/solarus-games/games/children-of-solarus/-/tree/ea57c2b76cc43690efa28f222082f9438d4d2e6d). Compare environmental affordances and foreground/background layering. Its license file still calls out Nintendo-content placeholders despite the free-assets remake goal.
- [Nintendo's original A Link to the Past manual](https://www.nintendo.co.jp/clvs/manuals/common/pdf/CLV-P-SAAEE.pdf). Compare visual priorities for direction, equipped items, and objectives.

These projects inform design and technical analysis. The candidate contains original drawing and sound synthesis code. Reference screenshots belong in comparison materials only.

Regression runs can verify collision, saved progress, and route availability. Release evaluation still requires a visible touch-only session with no debug state or fixture, a timed human run to evaluate pacing, and approval from the player. Measure real-device performance separately from desktop browser emulation. Keep the release branch and GitHub Pages untouched pending approval.

[Visual comparison and remaining quality gaps](docs/quality-comparison.md) pairs the prior release with the redesign and records what each benchmark still does better.

The Warden regression exposed a keyboard focus conflict: after a pointer-opened journal closed, Space reactivated Journal. Closing a journal opened by pointer or the I shortcut now returns focus to the canvas. Keyboard navigation through the Journal button keeps native focus restoration.

The Warden playthrough also exposed a pacing problem: both crypt shades followed the player into the arena and attacked during the boss's recovery windows. The ward now stops their pursuit at the arena threshold, keeping the fight focused on reading the Warden’s patterns. The regression route crosses the crypt and turns the lamps before taking on the boss.
