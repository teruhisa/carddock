# Build verification

## Attempt 1 — 2026-11-27

```
Result: spec defect
Test command: swift build && swift test
Test outcome: Build succeeded; 84 tests in 9 suites, 83 passed, 1 failed (T72), exit 1.
             SessionModelTests.swift:47 — selectedIDs was ["t4"], expected ["t1","t2","t3","t4"].
Requirements: R1–R46 all covered; every test passes except T72 (R15, R22).
Out-of-manifest reads: none (one attempted read of .gitignore was denied).
Notes: T72 builds the model with a 36 h gap, but the Trip fixture has a 46 h gap between t3 and t4,
       so under R15 the correct smart cluster is ["t4"]. T24/T25 confirm the rule. No implementation
       can satisfy both R15 and T72 as written. Fix belongs in the spec phase (test file), not the code.
```

Implementer notes on behavior the spec does not cover:
- Copies that fail verification are deleted from the event folder, so a bad copy is not later treated as "already imported".
- With only the photospicker scope, Google returns no email, so the account always shows as "Google account".
- "Already imported" is computed against the saved destination at scan time and not refreshed when the destination changes in the panel.
- Notifications and launch at login only work when running from the .app bundle built by `scripts/make-app.sh`.
- Video thumbnails show an icon (AVFoundation is not on the spec's framework list).
- The app shell compiles but was not launched.

## Attempt 2 — 2026-11-28 (blocked, not counted)

```
Result: not verified
Test command: swift build && swift test
Test outcome: Exit 69 before compiling. Xcode was updated to 27.2 (27B52) since attempt 1 and its
             license agreement has not been accepted ("sudo xcodebuild -license").
Requirements: coverage mapping complete for R1–R46; pass/fail unknown.
Out-of-manifest reads: none.
Notes: Test change since attempt 1 is limited to approved spec revision 1 (T72 gap 36 -> 72).
       Rerun after the user accepts the Xcode license. Attempts counter left at 1.
```

## Attempt 2 — 2026-11-28 (rerun after Xcode license accepted)

```
Result: pass
Test command: swift build && swift test
Test outcome: Build exit 0 on Swift 6.4.2 (1 warning, 0 errors); 84 tests in 9 suites passed, 0 failed.
Requirements: R1–R46 all covered and passing (T72 now passes with Fx.prefs(gap: 72)).
Out-of-manifest reads: none.
Notes: Only test change since base is approved spec revision 1 (T72). Build warning: Swift 6.4 flags a
       [weak self] capture inside a strongly captured Task at Sources/CardImport/AppController.swift:273.
       Confirmed independently by the orchestrating session (84/84 passed).
```

## Rev 3 build — 2026-11-28 (existing event folders, R47–R50)

```
Result: pass
Test command: swift build && swift test
Test outcome: Build exit 0; 91 tests in 10 suites passed, 0 failed.
Requirements: R1–R50 all covered and passing (R47 T85; R48 T86 T91; R49 T87 T88; R50 T89 T90 T91).
Out-of-manifest reads: none.
Notes: All test files match the hashes recorded at spec approval. The model adds a public read-only
       `existingFolderName` helper not listed in the spec (harmless). The app shell (segmented control,
       folder picker, suggestion chip) compiles but is not covered by automated tests.
```
