# Pokemux agent rules

Applies to the web client (repo root) and the native iOS app (`ios/`). Joy's global rules in `~/.claude/CLAUDE.md` also apply. Where the two disagree on UI, this file wins for Pokemux.

## UI and UX: design it, do not assemble it

Joy has rejected UI that was "thrown together". Every rule below comes from his own words in earlier sessions. An agent that breaks one has not finished the work.

**The design decision is yours.** You own layout, look and style. Do not ask Joy which of two values, shapes, spacings or placements to use when a rule below, the spec, or the neighbouring elements already settles it. Decide, apply it everywhere it applies, and tell him in one line what you chose and why. Ask only when two rules below genuinely conflict and the spec is silent. Then ask once, with a recommendation.

1. **Reference first.** Before you change or add a control, read the web client's version (`index.html`) and the spec (`spec/styling.md` and the file for that area; it lives in the `docs/client-spec` worktree). The iOS app is a faithful port. Do not invent styling for anything Joy did not ask you to change.
2. **One look per kind of element.** Controls of the same kind share radius, height, padding, border, font size and colours, everywhere. Adjacent controls must match unless the spec gives a reason. Before you finish, list the neighbours of what you touched (same row, same column, same drawer) and compare the numbers. A mismatch you leave is a defect, and so is any sibling of a defect you fixed.
3. **Reuse the canonical piece.** Radius, colour, chip, gauge, menu cell, grip and toast each have one implementation (`Theme`, `Motion`, `SwipeChip`, `grip`, `Toast`, the Send options cell). Extend it. Do not write a second look-alike. If a visual recurs and no canonical piece exists, build one in the same change.
4. **Take values from tokens.** Corner radius, spacing and sizes come from the existing scale in the spec and `Theme`/`DockMetrics`. Never type a new number. Radius scale today: 4 shortcut keys and tags, 8 action-column buttons, thumbnails and menu cells, 10 menus and wings, 13 joystick, pill shapes at half their height.
5. **Align and space deliberately.** Edges line up. Margins and padding repeat. No dead space: size a row to its content. A control never covers content the user needs, and nothing sits under the notch, home bar or keyboard.
6. **Every actionable thing says so.** Anything that does something on tap, press or drag has a visible affordance, a pressed state and a label or icon whose meaning is clear without help. Anything that does not act must not look like it does.
7. **Every gesture shows progress.** A gesture that commits at a threshold shows direction and progress while it runs, on the edge it moves toward, using the pull chip and its gauge, and it says what releasing will do (`SwipeChip`). It never commits silently.
8. **Motion explains cause.** Animate so the user sees where something came from and where it went. A change that restarts from the end state instead of continuing from the current position is a bug.
9. **Remove what carries no information.** No decorative text, no gap the user cannot use, no button that automation makes unnecessary.
10. **Legible by default.** Never shrink text to fix a rendering fault. Touch targets are large enough for a thumb. Check both light and dark surfaces the app has.
11. **Same behaviour as the user expects from the platform.** Use the system's own pattern before a custom one when the user would expect it (keyboard, paste, share, selection). Do not add a parallel pattern beside it.
12. **A tap outside dismisses. A drag you started finishes.** Dismissal and cancel behaviour is consistent across every popup, drawer and chip.

## Before you say a UI change is done

- Run it in the simulator (iOS) or the browser (web) and look at it. Read the screenshot: check alignment, radius, spacing and overlap against the neighbours, not only that the element exists.
- Compare with the web client side by side when the change is a port. Different wrapping, size or radius is a defect.
- Show a screenshot with the claim, and name the measured numbers you matched.
- Keep a ledger of every request Joy made this session and its state. Do not lose one across a compaction. Say whether each fix is on his phone, not only merged.
- Name the UI tests a commit can break with a `Tests: ClassA/testName ClassB/testName` line in its message (`Tests: NONE` for none; a bare class name runs the whole class). `ios/scripts/regress.sh` runs the unit tests plus those tests plus any test that failed last time; without the line it maps the changed files (`ios/scripts/ui-test-map.txt`) and runs every class for an unmapped file.
- **No test run may take more than 2 minutes without Joy's permission, and he says the answer is basically no.** `regress.sh` estimates the run from the measured durations in `state/ios-ui-durations.tsv` and refuses one over 2 minutes; `--long` overrides it only with his permission. A slow test is a defect to fix: wait on a condition, never sleep or let a timeout expire.
- Ask whether each real defect has siblings of the same kind, and fix them in the same change.

## Testing manners

Joy has had to stop an agent because its test runs left him unable to work. The principles come first. The practices after them follow from the principles and do not replace them.

**Principles**

1. **The Mac is Joy's working machine, not a test rig.** He works on it while you test. A simulator, `xcodebuild`, the fixture's browser and any loop you start all take CPU and memory from him.
2. **A run buys one piece of evidence.** Before you start one, name the claim it will prove. Run the smallest test that proves that claim. A run that only repeats a known result is waste.
3. **Think before you rerun.** When a test fails, read its output, its screenshots and the code until you know why. A cycle of guess, rebuild and rerun costs minutes of his machine for each guess.
4. **Leave the machine as you found it.** Whatever you started, you stop when it has given you its answer, whether the run passed, failed or was abandoned.
5. **Know what you cost.** Check the load before a long run and while it runs. If Joy says the Mac is slow, stop everything you started first, then answer him.

**Practices**

- Run one UI test, or one class, at a time with `ONLY=`. Prove logic with unit tests, which need no fixture and take seconds.
- Do not start a background screenshot or polling loop. Use the screenshots the test writes itself (`shot(...)`, `TEST_RUNNER_PMX_SHOT_DIR`).
- Run `regress.sh` once for a batch of commits, at the end of the batch. Never run two back to back. Do not run `--full` unless Joy asks.
- When a run ends, stop the fixture (`pkill -TERM -f tests/browser-fixture.mjs`) and shut the simulator down (`xcrun simctl shutdown <udid>`).
- Before a run longer than a few minutes, look at the load (`ps -axo pcpu,command -r | head`). If Joy is working, run only the test the claim needs, or wait.

## Where things live

| Area | Source of truth |
|---|---|
| Behaviour and exact numbers | `spec/*.md` (branch `docs/client-spec`) |
| Web reference | `index.html` |
| iOS design tokens | `ios/Pokemux/UI/Theme.swift`, `InputDock.swift` (`DockMetrics`), `Motion.swift` |
| iOS install on the phone | `ios/scripts/refresh.sh --force` (needs the phone reachable) |
