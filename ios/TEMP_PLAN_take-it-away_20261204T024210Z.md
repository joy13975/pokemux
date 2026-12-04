## OBJECTIVE
Close the remaining gaps between the native iOS Pokemux app (this worktree, branch feat/native-port) and the web client, using the shared spec at /Users/joy/code/pokemux-worktrees/client-spec/spec/*.md as the contract and the conformance reports in /tmp/pmx/conformance/*.md as the gap list. The user wants the native app to behave and look like the web client without being hand-held through each feature, verified on the simulator screen against the fixture. Long-term goal: a fully native Swift Pokemux app, free Apple ID signing.

## SUCCESS CRITERIA
For every gap item closed: (1) a failing unit test first when a test can state the behavior; (2) a UI test or scripted run on the iPhone 17 Pro simulator against the fixture, with a screenshot I actually look at, showing the spec'd behavior on screen; (3) the affected unit tests pass; (4) committed locally on feat/native-port; (5) installed on the phone with scripts/refresh.sh --force at milestones. No test cmux workspaces or fixture helper processes left behind.

## THE QUESTION, VERBATIM
"keep closing gaps, verify on-screen properly, and stop stopping with "next ...". if you feel like stopping and letting me check direction, use /infer-user-stance"

## FILTERS I ADDED
NONE

## COST PROFILE
Local only: simulator runs, one fixture (/opt/homebrew/bin/node), ordinary tokens. No cloud spend, no push, no PR.

## DECISIONS
- Spec rules marked UNRESOLVED (FLOAT-48 Allow Paste prompt, TERM-34 reconnect delay) are decided by me and recorded: leave the system prompt (Settings > Paste from Other Apps > Allow removes it); reconnect 0.5 s doubling to 5 s.
- Selection pill (floating slot 5) is omitted until native selection exists (a dead control would be a silent fake).
- Fixture must run on /opt/homebrew/bin/node (Node 26); nvm v16 breaks its SIGTERM cleanup. Stop with SIGTERM, check log for "Owned browser fixtures removed". Memory file clean-up-cmux-tabs-after-testing.md.
- Run git as GIT_GUARD_CONFIRMED=1 git -C <literal path>.

## DOC INDEX
/Users/joy/code/pokemux-worktrees/client-spec/spec/{terminal,styling,input,gestures,floating,scratchpad,navigation}.md
/tmp/pmx/conformance/{terminal-styling,input-scratchpad,gestures-floating,navigation}.md
/Users/joy/code/pokemux-ios-worktrees/native-port/Pokemux (app), PokemuxTests, PokemuxUITests, scripts/sim-ui.sh
Fixture: /Users/joy/code/pokemux-worktrees/fixture-shell-owned (tests/browser-fixture.mjs, state/browser-fixture-info.json)

## WORK PROGRESS
Done: all committed on feat/native-port (9ab6748), installed on the phone, spec iOS-only rules committed on docs/client-spec (f9eb0c7). Review round 1 found spec drift (fixed). Fixture stopped and cmux clean. Remaining from /tmp/pmx/conformance2: Remote Desktop, landscape side controls, second-finger abandonment, pull to refresh, file references, hardware-arrow selection corners, live-follow keys panel pull, /api/connect on Reconnect.
