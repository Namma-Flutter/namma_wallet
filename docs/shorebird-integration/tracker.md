# Shorebird tracker

The plan is in `index.html`. Open it in a browser.

Go from top to bottom. Start a phase only after the one before it has passed.
Tick a step with `[x]` and update the status table.

## Status

| Phase | Who | Needs | Status |
| --- | --- | --- | --- |
| 0. Accounts and answers | Aathi, maintainer | | In progress |
| 1. Flutter and Android upgrade | Developer, then Aathi | Flutter 3.50.4 (confirmed) | Built. Aathi tests |
| 2. Update service | Developer | Phase 1 | Built. Aathi reviews |
| 3. Firebase silent push | Developer, then Aathi | Phase 2 | Built. Aathi tests |
| 4. Shorebird setup and commands | Aathi, Developer | Shorebird account | Done |
| 5. Android test | Aathi | Phases 3 and 4, Firebase project, phone | Not started |
| 6. iOS test | Maintainer | Phase 5, Mac, iPhone, Apple push key | Not started |
| 7. Store release | Maintainer, Aathi | Phases 5 and 6 | Not started |

CI/CD is on hold. It is not part of these phases.

## Safety rules

- Don't change `.github/workflows/` or the Fastlane files in this work.
- Never commit Firebase files, keystores, `.p8` keys, service account keys or passwords.
- Never copy files, IDs or names from the reference projects.
- Test only with `0.0.9+900`. Never upload that version to a store.
- After 0.0.9 is live, a push reaches every user. A person always sends it.
- Don't merge into `release` before both stores show 0.0.9.

## Phase 0: Accounts and answers

**Maintainer**

- [x] 0.1 Flutter 3.50.4 and the new Android build tools: confirmed.
- [x] 0.2 Privacy policy change: confirmed.
- [x] 0.3 Store files are built on the Mac: confirmed.
- [ ] 0.4 Turn on Push Notifications for the app ID `com.nammaflutter.nammawallet`.

**Aathi, with the common account**

- [x] 0.5 Create the Shorebird account and organization.
- [x] 0.6 Create the Firebase project with Google Analytics off. Add the Android and iOS apps, both with the ID `com.nammaflutter.nammawallet`.
- [x] 0.7 Save `google-services.json` in `android/app/`. Check that `git status` does not show it.
- [ ] 0.8 Add the maintainer to the Firebase project.
- [ ] 0.9 Create a Google service account that can only send Firebase messages. Save its key outside the repo.
- [ ] 0.10 Get a spare Android phone with Google Play and turn on USB debugging.

**Decisions:** all confirmed on 2 January 2027. The other steps can continue during phases 1 to 3.

## Phase 1: Flutter and Android upgrade

**Developer**

- [x] 1.1 Set Flutter 3.50.4 and Dart 3.14.4 in `pubspec.yaml`, and Flutter in `.fvmrc`.
- [x] 1.2 Move to Gradle 9.5.0, Android Gradle Plugin 9.3.1 and Kotlin 2.4.20, as in the reference Android project.
- [x] 1.3 Fix what breaks. Don't upgrade unrelated packages.
- [ ] 1.4 Format, code generation, `analyze` and all tests pass.
- [x] 1.5 A debug APK and the web app build.

**Aathi**

- [ ] 1.6 Install Flutter 3.50.4. This PC has 3.50.3.
- [ ] 1.7 Run the app. Import a ticket, scan a code, and check reminders and the home screen widget.

**Done when:** the app works as before.

## Phase 2: Update service

**Developer**

- [x] 2.1 Add `shorebird_code_push`.
- [x] 2.2 Add the service, its interface and the web version, and register them.
- [x] 2.3 Check for a patch on start and on return to the app.
- [x] 2.4 Show "Update ready. Close and reopen the app to apply it." once per patch.
- [x] 2.5 Tests U1 to U7 pass, and the web app builds.

**Aathi**

- [ ] 2.6 Review the code.

## Phase 3: Firebase silent push

**Developer**

- [x] 3.1 Add `firebase_core` and `firebase_messaging`.
- [x] 3.2 Android: use the Firebase file only if it is there.
- [x] 3.3 iOS: add the push entitlement, the "Remote notifications" background mode, and the step that copies the Firebase file if it is there. Add the file to `.gitignore`.
- [x] 3.4 Start Firebase on Android and iOS only, and subscribe to `shorebird_patch_android` or `shorebird_patch_ios`.
- [x] 3.5 Handle the push with the app open and in the background.
- [x] 3.6 Android: end the background process after a download, only if the app is not open.
- [x] 3.7 Update the privacy policy.
- [ ] 3.8 Tests U8 to U11 pass. Android and web build without the Firebase files.

**Aathi**

- [ ] 3.9 Run the app with the Firebase file and check that it starts normally.

## Phase 4: Shorebird setup and commands

**Aathi**

- [x] 4.1 Install the Shorebird CLI, then run `shorebird login` with the common account and `shorebird doctor`.
- [x] 4.2 Run `shorebird init` in this repo.

**Developer**

- [x] 4.3 Set `auto_update: false` and `flutter_version: 3.50.4` in `shorebird.yaml`.
- [x] 4.4 Add `scripts/shorebird_workflow.py` with release, patch and preview. It works on Windows and Mac, and stops if the Firebase file is missing or wrong.
- [x] 4.5 Add `scripts/shorebird_patch_push.py` with a check-only mode.
- [x] 4.6 Add the `make` commands, and a short guide in `README.md`.
- [x] 4.7 The scripts refuse wrong input and publish nothing when cancelled.

## Phase 5: Android test

**Aathi**

- [ ] 5.1 Create a throwaway signing key on this PC. Git must ignore it.
- [ ] 5.2 Create the Android test release, `0.0.9+900`, as an APK.
- [ ] 5.3 On the spare phone, uninstall the store app. This deletes its tickets. Install the test APK and open it once.
- [ ] 5.4 Send a push before any patch exists. No notification shows.
- [ ] 5.5 Run T1 to T17. Developer prepares a small visible change for each patch.

**Done when:** every Android result is filled in, and failed cases are fixed or accepted.

## Phase 6: iOS test

**Maintainer, on the Mac**

- [ ] 6.1 Check out the branch. Install Flutter 3.50.4 and the Shorebird CLI, and sign in with the common account.
- [ ] 6.2 Save `GoogleService-Info.plist` in `ios/Runner/`.
- [ ] 6.3 Create an Apple push key (`.p8`) and upload it to Firebase, under Project settings, Cloud Messaging.
- [ ] 6.4 Open the project in Xcode. Check that signing and Push Notifications show no errors.
- [ ] 6.5 Build and run the app on an iPhone.
- [ ] 6.6 Create the iOS test release, `0.0.9+900`, with development or ad hoc signing. Install it.
- [ ] 6.7 Run T1 to T17.

**Done when:** every iOS result is filled in. Developer fixes what fails.

## Phase 7: Store release

- [ ] 7.1 Developer: remove the test changes. Check the version, `0.0.9+16`, and set the release date in `CHANGELOG.md`.
- [ ] 7.2 Maintainer: merge the PR into `main` when all checks pass.
- [ ] 7.3 Maintainer: update Data safety in Play Console and App Privacy in App Store Connect.
- [ ] 7.4 Maintainer: put both Firebase files and the Android upload key on the Mac.
- [ ] 7.5 Maintainer: build the Android and iOS store releases. Note the Xcode and CocoaPods versions.
- [ ] 7.6 Maintainer: upload those exact files to Play internal testing and TestFlight.
- [ ] 7.7 Aathi and maintainer: run R1 to R5.
- [ ] 7.8 Maintainer: merge into `release`, then promote both apps to production.
- [ ] 7.9 Maintainer: create the tag `v0.0.9+16` and the GitHub release.
- [ ] 7.10 Aathi: delete the `0.0.9+900` test release from Shorebird.

## For each later fix

1. Fix it in `main` with a normal PR.
2. Create `hotfix/<name>` from the release tag and copy only the fix into it.
3. Run `make shorebird-patch`. Choose `staging`.
4. Test it with `make shorebird-preview`.
5. Send it to 10% of users, check the console, then raise it:

   ```sh
   shorebird patches promote --release-version 0.0.9+16 --patch-number 1 --rollout 10
   shorebird patches rollout --release-version 0.0.9+16 --patch-number 1 --percentage 100
   ```

6. Run `make shorebird-push` once.

If a patch is bad, roll it back:

```sh
shorebird patches rollback --release-version 0.0.9+16 --patch-number 1
```

## Test cases

### Automated

| ID | Case | Expected |
| --- | --- | --- |
| U1 | Shorebird is not available, such as in a debug build | Returns `null`, no download |
| U2 | The app is up to date | Returns `null`, no download |
| U3 | A new patch exists | Downloads once and returns its number |
| U4 | A patch is already waiting for a restart | Returns its number, no second download |
| U5 | Two checks at the same time | One download, same result for both |
| U6 | No network, or the download fails | Logs the error, returns `null`, and a later check works |
| U7 | The same patch is found again | The message shows only once |
| U8 | Background download ends while the app is open | The process is not ended |
| U9 | A push of another type arrives | No patch check |
| U10 | Firebase fails to start, or its file is missing | The app starts, and the check on open still works |
| U11 | The app runs on the web | No Firebase and no patch check |

### On phones

| ID | Case | Expected | Android | iOS |
| --- | --- | --- | --- | --- |
| T1 | Start with no patch | App works, no message | | |
| T2 | Start with a code patch available | Message shows. New text after a full restart | | |
| T3 | Return to the app with a patch available | Same as T2 | | |
| T4 | Patch downloaded, app reopened without a full restart | Old text, no crash | | |
| T5 | App closed by the system, push sent, app opened once | New text on the first open. iOS may delay the push | | |
| T6 | Patch adds an image and shows it | Image shows after a restart | | |
| T7 | A second patch changes that image | New image shows after a restart | | |
| T8 | Start in airplane mode | App works. Patch arrives once online | | |
| T9 | Network lost during the download | App works. A later check finishes it | | |
| T10 | Patch rolled back | Old version after a check and a restart | | |
| T11 | Saved tickets and settings after a patch | Nothing lost | | |
| T12 | Reminder and home screen widget after a patch | Both work as before | | |
| T13 | Push with the app open | Message shows, app stays open | | |
| T14 | Push with the app in the background | No notification. New text after a full restart | | |
| T15 | App swiped away, push sent | Android: usually downloads. iOS: nothing until the app is opened | | |
| T16 | Notification permission denied, push sent | Patch still downloads | | |
| T17 | Patch on `staging`, opened with `shorebird preview` | Patch works. A normal install doesn't get it | | |

### Store release

| ID | Case | Expected | Android | iOS |
| --- | --- | --- | --- | --- |
| R1 | Update from `0.0.8+15` to the new release | Tickets and settings are kept | | |
| R2 | Shorebird Console | Shows the same version as the store | | |
| R3 | `staging` patch on the store version | Patch works, and store users don't get it | | |
| R4 | Push to the store version | No notification, app works | | |
| R5 | TestFlight and Play internal install | A small patch installs on the store-signed build | | |

## Notes and problems

| Date | Phase | What happened | Fix |
| --- | --- | --- | --- |
| 2 Jan 2027 | 1 | Two tests in `district_layout_parser_test.dart` fail on every branch since 1 January. They expect the year 2026, but the parser adds the current year | Needs its own PR |
| 2 Jan 2027 | 1 | `android-lint.yml` uses Gradle 8.14.3. The new Android Gradle Plugin needs 9.5.0, so that check fails | The maintainer changes the workflow |
| 2 Jan 2027 | 1 | Flutter 3.50 deprecates `material.dart` | `analysis_options.yaml` ignores it until the app moves to `package:material_ui` |
