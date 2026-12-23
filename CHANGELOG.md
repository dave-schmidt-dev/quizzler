# Changelog

Noteworthy user-facing changes are recorded here. This project follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- A local diagnostics pilot records private sync status and lifecycle facts without study content.
- A native SwiftUI CS0-004 synthetic investigation case, separately validated from quiz packs and labeled as practice rather than exam readiness.
- Resume session: leaving a session or relaunching the app keeps your place, and Today offers "Resume session · N of M". Questions answered elsewhere in the meantime are skipped, never recorded twice.
- Keyboard shortcuts in a session: 1-9 choose an answer and S skips; Return (check or continue) and Esc (end the session) are bound, with Mac verification at the next release milestone.
- The investigation lab keeps your phase, answers, pins, response and note when you leave and come back; Replay or submitting the handoff clears it.
- The session summary opens each missed question with its answer and explanation, and Next session sits beside Retry.
- Progress starts due reviews and missed-question retries directly; Today and Progress support pull to refresh.
- Mac: a Session menu (check or continue, skip, end session) that follows the current question, and the Mac tab bar hides inside a session like the phone's.
- Debug builds can install a partial pack with questions held for review; Courses and Progress label it "Partial: X of Y reviewed questions installed; Z held for review". Release builds refuse partial packs.
- Certification campaigns can set questions aside: a quarantine frontier certifies the remaining subset, and `scripts/pack_quarantine.py` moves the held questions out of the installed pack and restores them.
- Every campaign certification records an issuance receipt in its ledger.
- A new campaign can inherit a prior certified campaign's census (`certification_campaign.py init --inherit-from-ledger`), so only new or changed questions need a reviewer recheck. Any change to the subject, source, waivers, grounding, verifier or pack identity refuses inheritance.
- `scripts/review_captures.sh` saves a named screenshot of every primary screen under `.logs/captures/` for design review.
- Verify-once release gate: each gate step is a declared leg (`gateLegs` in `.release/release-adapter.json`) whose pass is recorded as a receipt keyed by a digest of its inputs, so an unchanged leg is reused from any worktree instead of rerun. Every gate attempt keeps its own transcript under `.logs/test-gate/`.
- `app/verify-release-ui` runs the screen-seizing UI legs (`ui-phase`, `accessibility`) once, from the release checkout, after the walkthrough. It seizes the screen and is never run from a hook.

### Changed

- Rows that start or continue work, and the question Report button, use the approved motif icons in the muted ink.
- Every open-ended wait (packs, reviews, question history, saves, report checks) shows the approved card-shuffle motif instead of a spinner; Reduce Motion holds it still.
- Pack lint rules share one single-answer index guard, preserving existing findings and rejection of boolean answer keys.

- Nine Python regression suites are grouped by responsibility with shared fixtures; all existing tests remain in the default discovery runner.
- Native progress merge models, reduction/compaction and canonical encoding live in three focused files, with a full-shape canonical golden preserving their wire behavior.
- `app/test-gate.sh` runs every leg even after one fails and exits non-zero naming each failed leg; it used to stop at the first failure. The aggregate gate now also runs the headless native phase, so the pre-push hook's separate `--phase native` call reuses that receipt. `QUIZZLER_GATE_MODE` (`release` default, `headless`, `ui-verify`, `full`) selects the legs.
- `app/release-testflight`, `app/release-status` and `app/deploy-testflight` run from the tool-owned release checkout instead of this tree (`releaseCheckout`; `question-packs` is copied in because its course packs are gitignored). They need an apple_developer sibling that provides `release_tools/templates/release_checkout.sh`.
- The gate sources the apple_developer simulator library from the sibling next to the checkout instead of a fixed owner path.
- The fixture-isolation, artifact-metadata and runner-manifest gate legs and `npm test` run through `uv` with declared PyYAML, so they no longer depend on packages installed into the default `python3`.
- The default Codex verifier (`codex-terra-high` profile and the `codex` critic provider) now requests `gpt-6.1-terra` instead of `gpt-5.6-terra`. Packs already certified keep their stamps and still install; a new default-profile campaign cannot inherit a census from a `gpt-5.6-terra` campaign, because a verifier model change refuses inheritance, so its first campaign runs a full census.

- The cold-launch Zero Delta sting now holds its finished lockup for 600 ms and fades
  out over 180 ms instead of cutting away the instant the animation settles.
  The completion fail-safe moves from 2 s to 3 s to cover the hold.
- The investigation lab appears on Today only while the CySA+ course is selected.
- Question feedback shows the verdict first, then the explanation, then the Leitner card; right and wrong choices are marked by colour, icon and caption. Check Answer stays pinned at the bottom.
- Learn new serves only questions you have not answered yet.
- Lowering the maximum Leitner level asks for confirmation and shows saving, failure and retry.
- Reporting a question closes the sheet on send with a saved confirmation, keeps Send above the keyboard, and asks before discarding a draft.
- The investigation lab confirms Replay, pins the handoff checklist, and unlocks phases in order.
- Explanatory notes on Progress, Today and the lab open from info buttons, and Settings explanations are section footers. How reviews work sits below the Today card.
- Pending sync shows as a warning rather than an error; labels and terms are used once and consistently ("Scheduled review", sentence case).
- A `difficulty-miscalibration` reviewer finding is advisory and no longer blocks pack certification.
- One shared rule (`scripts/pack_discovery.py`) now decides which question-pack files are installable, replacing seven copies in the manifest builder, pack linter, asset bundler, both git hooks and tests. `_`/`.`-prefixed files are never packs; a `manifest.json` inside a course directory is now linted and freshness-checked like any pack, because the native bundler ships it.
- Pack content digests use CryptoKit SHA-256 instead of a hand-written implementation; digest output is unchanged.
- QuizzlerKit keeps one asset-manifest type (`NativePackAssetManifest`); the duplicate `QuestionAssetManifest` wrapper and the unused `PackQuestionID`/`QuestionKey` typealiases are removed. The wire format is unchanged.
- Screen-seizing verification is milestone-only (INV-14). `app/test-gate.sh --phase native`, which pre-push runs, is now headless (QuizzlerKit, app unit, and snapshot tests); the XCUITest journeys moved to the new `app/test-gate.sh --phase ui`, run only before a release candidate, an owner-qualification install, or a walkthrough. No git hook runs a UI test or requires a UI receipt.

### Fixed

- Totals and the missed-question count no longer drop for a moment while an answer is being saved.
- A second device joining an iCloud account no longer re-sends operations the server already holds on every sync pass, which could stall sync once the account had 250 or more recent operations.
- Saving progress on a device that already holds the maximum number of retained sync operations no longer writes a checkpoint the app cannot load on the next launch; the oldest already-acknowledged operation is dropped instead.
- iCloud progress sync no longer gets stuck in a permanent rebase loop about a month after first use, when the server prunes old operations that this device still holds as acknowledged.
- An iCloud account switch (or container change or token expiry) that happens while the progress checkpoint cannot be written is no longer forgotten: sync stays blocked until the recovery is saved, so the new account's data cannot merge into the old account's progress.
- A corrupt or inconsistent CloudKit progress checkpoint no longer crashes the app at every launch: it is moved aside (kept for inspection) and replaced by an empty checkpoint that re-syncs from iCloud. A checkpoint that is merely unreadable, for example before first unlock, is left untouched and the launch continues without persisting.
- The fact-check critic no longer clears questions on a malformed reply: an object without a `findings` list, or a reply with a missing or non-numeric `checked` count, is recorded as unchecked coverage instead of a clean pass.
- Hook test fixtures use current source bytes when size exceptions are removed, avoiding false failures in cloned checkpoints.

- Mocked Codex and OpenCode critic tests no longer depend on either CLI being installed.
- Edge-swipe back works again on Your courses.
- A legacy question at Leitner level 6 or 7 records its true prior level on its first review under the level-5 cap.
- An issue-report send failure no longer forces a spurious progress rebase.
- The app's pack bundling step now runs the full install gate (coverage blueprint, L23/L27, lint criticals and course distribution) and bundles the exact bytes it checked; it previously checked only the native contract and certification freshness.
- Campaign certification reads the pack once, holds a per-pack lock, and refuses if the pack or grounding changes before the stamp is written.
- A remediation round can no longer change a pack's subject, source directive or identity while re-grading only the edited questions. Campaigns started before this change must restart; existing certifications are unaffected.
- A pack rejected for both lint findings and a stale certification now reports every reason, not only the certification.
- A push from a linked worktree no longer lets the pre-push gates' test repositories write into the pushing repository (its config, branch and index); the hook clears the Git location variables it inherits.

### Removed

- The retired browser application, HTTP/shared-progress runtime, and browser test runner. iOS and Mac Catalyst are the supported Quizzler clients.
- `scripts/recert_sweep.py`, the always-failing retired live-certification stub, and its tests.
- `scripts/lint_hook.py`, an unwired stdin lint adapter, its tests, and the `zz-hooktest-` course-directory carve-out in the manifest builder, asset bundler, lint runner and git hooks.
- The retired `certifying` argument of `hybrid_verify.run_hybrid`, which only raised, and the `_hybrid_certifier` hand-off to `verify_pack.main` that hybrid always passed as `None`.
- The unreachable live-stamping branch of `verify_pack.main`, its `_hybrid_certifier` parameter, and the multi-provider panel plumbing in `verify_pack` (`_run_layer_c_panel`, `_adapt_panel`). A review pass never certified; its output and exit codes are unchanged.
- `app/scripts/build-native-pack-assets.py`, a superseded pack bundler with no caller (the Xcode phase runs `scripts/build_pack_assets.py`).
- `scripts/hooks/pre-commit` and `scripts/hooks/pre-push`, wrappers that only exec `.githooks/`. Run `scripts/hooks/install.sh` in each clone to set `core.hooksPath` to `.githooks`.
- The unused `true_false` and `matching` native renderers (`TrueFalseQuestion`, `MatchingQuestion`, their `Question` cases, answer selection and shell branches, and preview fixtures) and the `PackLoader` legacy digest allowlist that only admitted them. A pack using either type is still rejected at load; `QuestionType` keeps both raw values so existing progress and issue records decode.
- `scripts/security_plus_consolidation.py`, the finished staging validator for the retired Security+ course, and its staging-topology tests (`tests/test_security_plus_final_review.py`). The three certification guard tests it carried now live in `tests/test_install_gate.py`; archived and staged question files are untouched.
