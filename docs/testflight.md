# Invite a partner to Everafter on iPhone and Mac

Use one [App Store Connect](https://appstoreconnect.apple.com/apps) app with iOS and macOS builds. Send an email invitation to an external TestFlight group. Keep public links off. TestFlight gives your partner the app. An event invitation grants editing access to one event.

## Set up the app once

1. Wait for [Apple Developer Program](https://developer.apple.com/programs/enroll/) activation. In Xcode → Settings → Apple Accounts, check that the enrolled team appears. Find its team ID under Membership details in the [developer account](https://developer.apple.com/account/).
2. Check [Identifiers](https://developer.apple.com/account/resources/identifiers/list) on the enrolled team for the explicit App ID `studio.everafter.everafter`. If needed, [register it](https://developer.apple.com/help/account/identifiers/register-an-app-id/). If the old Personal Team still holds it, check the selected team and contact Apple before changing IDs. Changing an ID creates a separate app with different local storage.
3. In App Store Connect, use **Apps → + → New App**. Select iOS and macOS, English, the registered bundle ID and a unique SKU such as `EVERAFTER-PLANNER-01`. Try **Everafter Event Planner** if the name is available. If the iOS record already exists, [add macOS to that record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/). Leave the partner off the App Store Connect team.

**Full Access** on the New App form applies to your App Store Connect team. If you are the only account holder and have no other users, leave it selected. [Apple's team access settings](https://developer.apple.com/help/app-store-connect/manage-your-team/edit-access-to-apps) are separate from public release, TestFlight invitations and event access.

## Archive and upload both builds

From the project root on a Mac with Xcode and Flutter, load your Flutter environment. If you installed Flutter in this project's local tool directory, run `source .tooling/env.sh`.

```sh
flutter pub get --enforce-lockfile
python3 tool/archive_apple.py
```

This checks unsigned archives in `build/testflight/preflight`. It verifies the bundle IDs, matching versions, processor support and Mac category, and scans app files for plan backups, setup codes and invitations. These archives cannot be installed through TestFlight.

For signing, replace `YOURTEAMID` with the enrolled team's ten-character ID.

```sh
python3 tool/archive_apple.py --team YOURTEAMID
```

Xcode manages development signing for the archives. The command leaves the project's signing team unchanged and prints the paths under `build/testflight/signed`. It never uploads anything. For future uploads use a higher build number, for example `--build-number 21` after build 20, or increment the number in `pubspec.yaml`.

If Apple rejects just one platform, rebuild that platform with a new number. For example, to replace Mac build 20 while keeping iOS build 20, use `python3 tool/archive_apple.py --platform macos --team YOURTEAMID --build-number 21`. For the next joint upload choose a number higher than both.

For Mac archives the script passes the signing identity and team to the Runner target through `AppInfo.xcconfig`. A global `CODE_SIGN_IDENTITY` can leave a development signature on Swift package resource bundles after Xcode signs the app for distribution. The archive check rejects that condition. The file picker's privacy manifest belongs under the Mac app's resource seal.

Open each signed `.xcarchive` in Xcode Organizer. Confirm the platform, version, bundle ID and team. Validate, then use **Distribute App → TestFlight & App Store** with automatic distribution signing. **TestFlight Internal Only** prevents your partner from joining as an external tester. Keep both build numbers aligned. Do not submit for public App Store release.

After processing, complete [Apple's encryption questions](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance) for each build. Everafter uses HTTPS through Dart's HTTP client. The optional local host connection compares a SHA-256 hash of the host certificate. The project leaves the export declaration to the account holder.

## Configure private testing

Open **TestFlight → Test Information**. Supply your feedback email and review contact details. These suggested fields contain no real invitations or access credentials.

**Beta app description**

> Plan events together on iPhone and Mac. Keep a separate budget, calendar, to-do list, notebook and guest list for each event. Invite someone to edit one event and see who is active there.

**What to test**

> Create an event, add a dated to-do and check that it appears on the calendar. Reopen the app and confirm that your changes are still there. If you have a shared event on two devices, edit a note on one and check it on the other. Confirm that your private events stay separate.

**Beta review notes**

> No login is required. The app opens a local sample plan. Choose My events → New event, enter a name and select Create event. Add a note and a to-do, then switch back to the sample plan to verify that the two events have separate contents. Shared editing is optional and requires a single-use invitation from an event owner. A new install has no access to anyone else's events.

Create an internal group first, then an [external group](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/) named **Partner**. Add both builds and submit them for TestFlight review when prompted. Leave public links off. Once approved, invite the partner by email. Only use disposable sample events if Apple requests additional testing access.

## On your partner's devices

1. Install [TestFlight](https://testflight.apple.com/) from the App Store on both devices. Accept the email invitation using the same Apple Account on both, then install Everafter in TestFlight.
2. Open Everafter on the iPhone. The event owner creates an invite in **Manage access → Create invite → Copy invite code**. Send it privately. On iPhone, use **My events → Join event**, paste the code and name the device.
3. After the first device joins, create another invitation and repeat on Mac. An invitation lasts 15 minutes and works once. Creating a second one first cancels the previous one. Never send the host setup code.
4. Confirm both devices in **Devices with access**. Add a test note and check it appears on both. To withdraw access to the event, remove the device in Everafter. Removing someone from TestFlight alone does not revoke event access.

Each [TestFlight build](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) expires after 90 days. Upload replacements before then and add them to the same private group. Back up important local plans before removing or replacing an installation.
