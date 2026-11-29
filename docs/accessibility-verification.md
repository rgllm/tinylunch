# Accessibility verification

Local verification for [issue #7](https://github.com/rgllm/tinylunch/issues/7), 9 November 2026. This does not complete the physical iPhone VoiceOver acceptance check.

On 28 November 2026 these fixes were merged into `fix/prod-readiness`. The full suite passed on an iOS 27.2 simulator; see `docs/verification-food-estimates.md`. The physical iPhone check below is still open.

## Environment and reproduction

- Xcode 27.2, build 27B52; iOS Simulator SDK 27.2.
- iPhone 17 and iPhone 17e simulators, iOS 27.0, runtime build 24A434.
- Signing disabled with `CODE_SIGNING_ALLOWED=NO`. Debug fixtures supply estimates; simulator tests do not prove camera capture or on-device inference.
- Read the issue and comments with `gh issue view 7 --comments`.

The initial full run built the app and both test bundles. All 14 unit tests passed. Of 12 UI tests, the XXXL accessibility audit failed on two assertions: a 44-point target represented as `43.999999999999986`, and a possible text-clipping report for the editor's secondary introduction. The attached screenshot showed the full sentence. The editor now omits that secondary copy and its decorative badge at accessibility sizes, leaving more room for editing controls.

The initial command, executed before the CI-only instruction, was:

```sh
xcodebuild -project TinyLunch.xcodeproj -scheme TinyLunch \
  -destination 'platform=iOS Simulator,id=B19EDC7D-3FFC-48C2-A309-889D84D6E941' \
  -derivedDataPath /tmp/tinylunch-a11y-derived \
  -resultBundlePath /tmp/tinylunch-a11y-baseline.xcresult \
  -skip-testing:TinyLunchUITests/ScreenshotTests CODE_SIGNING_ALLOWED=NO test
```

The complete initial log is `/tmp/tinylunch-a11y-baseline.log`. The independent simulator build after the photo-picker actor fix succeeded; its log is `/tmp/tinylunch-a11y-build.log`. The successful targeted deletion test is `/tmp/tinylunch-a11y-history-navigation.xcresult`, with the command and output in the corresponding `.log`.

A new UI regression test also reproduced missing estimate context in the spoken History row, failure to present deletion confirmation from the saved detail, and the detail remaining open after its record was deleted. Deletion now uses a native alert on the current screen with an explicit Cancel button. The detail dismisses only after persistence succeeds. A unit test covers a blocked deletion, corrupt storage, and successful deletion.

## CI validation

At Rogério's request, compilation and simulator testing now run only in GitHub Actions. The [iOS workflow run](https://github.com/rgllm/tinylunch/actions/runs/42669525279) completed with failure on `main` at `4a2007681388f0f7712f4c1520a40187381dc76b`. It cannot validate the local fixes in this branch. No push, pull request, or additional workflow dispatch was performed.

Retrieved its status and logs with `gh run list -w iOS`, `gh run view 42669525279 --log-failed`, and `gh run view 42669525279 --log`. CI used Xcode 27.2 and an iOS 27.2 simulator. The app built and all 14 unit tests passed. Of 12 UI tests, 10 passed and 2 failed, with 3 assertion failures:

- `testAccessibilityAuditAtAccessibilityXXXL`: the same floating-point target comparison and editor text-clipping report reproduced in CI.
- `testCaptionAndHistoryNoteStayAboveTheTabBar`: at text size XXXL, the caption ended at y=787 and the tab buttons began at y=795. The 8-point gap missed the test's required 10-point clearance. The downloaded `layout-screenshots` artifact confirms that the scroll view reached its bottom before satisfying the clearance.

The capture scroll views now use the existing `clearsFloatingTabBar()` modifier, which provides 32 points of bottom scroll-content margin. The test's clearance assertion remains unchanged. This last correction was based only on CI logs, the screenshot and source inspection. It has not been compiled or tested. CI's separate smallest-iPhone step was skipped after the earlier test failure. A new CI run containing this branch is required before reporting the accessibility suite as passing.

Both ongoing local test runs were interrupted and the two simulators started for this task were shut down as soon as that instruction arrived. Their result bundles are **interrupted runs**, not passing verification of the full final suite. Before interruption, all 15 unit tests passed. The earlier targeted deletion UI test also passed, including cancellation, confirmed deletion, the empty state and persistence after relaunch.

The local changes still need CI validation of both test bundles, including:

- `testAccessibilityAuditAtAccessibilityXXXL`
- `testAccessibilityAuditMainFlow`
- `testAccessibilityAuditWhenAppleIntelligenceIsOff`
- `testDynamicTypeReviewEditSaveAndHistory`
- `testSavedMealAccessibilityAndConfirmedDeletion`
- `testDeletionOnlyReportsSuccessAfterPersistence`

The XXXL flow now doubles a portion, applies it, and checks the recalculated value in History. The final UI suite has not completed execution. The screenshot class creates App Store assets and is opt-in, separate from functional verification.

Result bundles and full command logs are local under `/tmp/tinylunch-a11y-final-audits.{xcresult,log}` and `/tmp/tinylunch-a11y-final-flow.{xcresult,log}`.

The existing audit helper filters contrast reports, some Dynamic Type reports, and visual reports without an accessibility element. A passing automated audit is therefore not an unfiltered contrast certification. Spoken order, rotor actions, focus restoration, announcement timing, and real camera/picker behavior still require a device check.

## Physical iPhone check still required

1. Enable VoiceOver. Open About privacy, read the medical notice, and close it. Focus should return to the invoking control. Take a photo and import another through PhotosPicker, checking labels, cancellation, and recovery.
2. Analyze a real meal. Focus should reach the review heading. Read foods in order, with one grouped description per food. Remove an item through the Actions rotor and confirm focus reaches Add food.
3. Edit a portion and apply it. Focus should return to that food and read the updated grams and energy. Check text entry and keyboard dismissal.
4. Save and listen for one complete “Meal saved” announcement. Open History, check estimate/subtotal labels and read-only foods. Cancel deletion, then confirm it. After deleting the last meal, focus should reach “No saved meals”.
5. Repeat at accessibility XXXL, in light and dark appearances. Scroll all content, check truncation and contrast, and reach Take photo, Choose photo, Options, Apply, Save and Delete. Check that announcements finish and controls are not read twice.

Record the device, iOS version, app build, and results in issue #7 before closing it. No physical iPhone pass was performed in this verification.
