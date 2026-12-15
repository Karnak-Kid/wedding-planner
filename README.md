# Everafter

Everafter is a Flutter and Dart wedding planner for Windows, macOS, Linux, web, iOS, and Android. Plan multiple events, each with its own budget, calendar, to-dos, notes, and guests. Keep an event private on your device or invite your partner to edit it with you.

![The wedding budget screen with three venue options and a breakdown of the selected estimate](docs/images/budget-desktop.png)

## My events

Open **My events** at the top of the planner to switch events. An existing plan appears here automatically. To start fresh, choose **New event**, enter a name and optionally a date and budget, then choose **Create event**. Your other events stay intact.

To plan together, open the event and choose **Share event**. On a configured device, enter a device name and choose **Start sharing**. Under **Manage access**, choose **Create invite → Copy invite code**. Send the code privately to your partner. They have 15 minutes to use it once in **My events → Join event** in the app or on your [hosted website](docs/sharing.md#use-the-web-app-on-a-phone).

Installing Everafter gives someone no access to your events. Only the selected event syncs with the invited device. See [Sharing and host setup](docs/sharing.md) for owner setup, offline edits, removing access, and Cloudflare deployment.

Select the initials at the top of a shared event to see [who has it open](docs/sharing.md#see-who-has-an-event-open). **Active now** shows the device names chosen when sharing or joining. Both owners and editors can see this list.

## Start planning

1. Open **Budget**. Select a venue card to see its projected total, cost per guest, and itemized estimate. The three starter options have labeled example prices.
2. Use **Add option** for a new scenario or duplicate an existing option through its menu. Edit the guest count to recalculate all per-guest items. Fixed costs stay the same.
3. Use **Add item** for a venue fee, catering quote, tax amount, service fee, or another expense. The total includes only the items you enter. Select the budget target to edit it.
4. Open **Calendar** for month, week, and day views. Create timed or all-day events, including events spanning several days. Search, jump to a date, or choose a time slot in the day view. On a desktop month grid, drag a one-off event or dated to-do to reschedule it. Undo is available after a move.
5. In **To-dos**, set a due date to show a task on the calendar. Its details and completion state are shared between both views. An undated task stays in the task list.
6. Use **Notes** for vendor conversations and ideas. Search titles and note text. In notes and other writing fields, a wavy underline marks a possible misspelling. Right-click the word, or touch and hold it on a phone, to see suggested spellings. Choosing one replaces that occurrence. You can keep typing and leave any word as written. Spelling checks run locally in English.
7. Open **Planner settings** to rename the selected event or change its date on the calendar.
8. Open **Guests** to build the bride’s and groom’s lists. A **+2** beside Maya’s name means she is bringing two companions, so three people count toward her side’s total. Guests coming alone have no count beside their name. Venue estimates keep their own guest counts so you can still compare different wedding sizes.

Tap the star beside a name to include that guest and their companions in **Likely to come**. Starring Maya with **+2** adds three to the likely total. Select **Full total** to see everyone or **Likely to come** to see starred guests. A checkmark marks the selected view. The small number beside each list title counts everyone on that side in the current view, including companions. Searching narrows the names shown and leaves those headcounts unchanged.

To change the order, drag the dotted grip on the left of a guest up or down within that side’s list. You can start moving immediately with a mouse or your finger. Click or tap the name to edit the guest, or swipe over the name to scroll on a touchscreen. You can also focus a guest with the keyboard and use **Alt + Up** or **Alt + Down**. Existing lists keep their alphabetical order until you rearrange them. Once a side has a custom order, new guests on that side appear at the end.

### Copy a line item

In **Budget → Cost breakdown**, open the **⋯** menu beside an item. **Duplicate item** puts a copy directly below it. If the event has more than one venue option, **Copy to another option** shows how much the item would add to each one. Choose a destination to append the item there. Tap **View** to switch to that option or keep working where you are.

The copy keeps all quotes and the selected price. Per-guest prices use the destination's guest count. Editing either item leaves the other unchanged.

### Rearrange the budget

Drag a wedding option by the dotted grip at the bottom left of its card. Use **Edit** at the bottom right to change the name, description or guest count. The adjacent menu lets you duplicate, move or delete the option.

Under **Cost breakdown**, drag a line item up or down within its option. On a phone, hold the grip near the edge to scroll. You can also open the card or row menu and choose **Move earlier** or **Move later** for options, or **Move up** or **Move down** for items.

With keyboard focus on a card or row, hold **Alt** (**Option** on Mac) and use **Left** or **Right** for options, or **Up** or **Down** for items. Each item keeps its quotes and prices. The new order syncs with other editors. Each person keeps their own selected option.

### Guest list CSV files

Use **Export CSV** to save both lists in their displayed order. Importing into an empty guest list or replacing the list restores the order of the rows within each side. Merging into a populated list keeps existing custom positions. To import a spreadsheet, save it as UTF-8 CSV. Use one row per named guest and enter `bride` or `groom` for the side. The `additional_guests` column is optional and defaults to zero.

```csv
name,side,additional_guests,likely_to_come
Maya,bride,2,yes
Sam,groom,0,no
```

Choose **Import CSV** to review the changes before saving. A merge matches on the guest’s name and side, ignoring capitalization and extra spaces. Changing Maya’s companion count in the CSV updates her existing entry. A Maya on the other side stays separate. When a match is ambiguous, choose which guest to update or add a new guest. Merging keeps guests that are missing from the file.

The `likely_to_come` column exports `yes` for starred guests and `no` for everyone else. Importing `yes` adds the guest and their companions to the likely count. Importing `no` clears the star. The importer also accepts `true`/`false` and `1`/`0`. A blank cell or an older CSV without the column preserves a matched guest’s star when merging. For new guests and replacement lists, a blank or missing value defaults to unstarred. The preview shows the resulting likely count.

Older exports with an `id` column still match by name and side. Use the guest editor to rename a guest or move them between sides. The guest list starts empty. Full-plan backups include guests and their stars. Exported files contain guest names in plain text.

![A sample guest list showing nine people on the bride’s side, seven on the groom’s side, and sixteen in total](docs/images/guest-list.png)

### Comparing quotes for a line item

In **Budget → Cost breakdown**, choose **Compare quotes** on a line item such as catering or photography. Your current price becomes **Original quote**. Use **Add quote** to name an alternative and enter either a fixed price or a price per guest. Choose the quote you want and select **Save options**. Adding another quote leaves the current selection in place.

The line item then shows the selected quote’s name. Click that name to switch quotes directly in the row or choose **Manage quotes** to edit the alternatives. Only the selected quote contributes to the line amount and venue total. Per-guest quotes use the venue’s guest count. Quotes and selections are saved with the plan and included in backups.

![A sample line item with a fixed venue quote and a per-guest alternative](docs/images/line-item-quotes.png)

### Venue photos

In **Budget**, click or tap the circular photo icon in the upper-right corner of a venue thumbnail and choose a JPEG or PNG from your device. Use the same icon to replace the photo later. The **Selected** badge in the upper-left corner marks the venue you’re comparing. Adding a photo leaves that selection unchanged. The app accepts files up to 20 MiB and saves a compact copy without the original image metadata. To bring back the illustration, open the venue’s **⋯** menu and choose **Remove photo**.

Venue photos are included in event backups and sync with editors when you share an event. Fresh installations still start with the illustrated sample venues.

### Currencies and favorites

Choose **Currency** at the top of **Budget** and search by name or code. Select a currency to see converted totals, individual costs, and your remaining budget. Use the star beside a currency to pin it to **Favorites**. Each device saves its own selection, favorites and custom rates for each event. These settings are included in your local backups.

Switching currencies preserves the prices you already entered. The picker shows the date of the [offline reference rates](docs/currency-rates.md). Use the edit icon beside a currency to enter your vendor's exchange rate. Enter amounts in the selected currency. Everafter keeps the full conversion in the event’s original currency, including when it multiplies per-guest prices. Rounding happens when a price is displayed.

Calendar entries can repeat daily, weekly, or monthly, with an optional last date. Series edits and deletion apply to the whole series. A monthly event on the 31st skips months without a 31st.

### Planning on iPhone and Android

Switch tools with the bottom tabs. Each tool remembers your place. Tap the active tab again to scroll to the top. On Android, Back closes an editor first and returns to Budget from another tab. On iPhone, use Cancel or Close to leave an editor.

- **Budget** shows the projected total, spending progress and remaining budget. Swipe through venue cards to compare prices. Tap a card to select it and show its costs, or use the options menu to jump to another venue.
- **Calendar** opens to this week. Pick a date to see the agenda, swipe to move between weeks, or choose Month or Day. Tap the date heading to jump further ahead.
- **To-dos** lets you switch between open, completed and all tasks. **Notes** searches both titles and text.
- **Guests** lets you switch between sides and filter by likely attendance. Open the three-dot menu for CSV import, export and file format help.
- Tap the **settings gear** to edit event details, export a plan file or review a backup before replacing the selected event.

[Mobile review and test coverage](docs/mobile-review.md) · [Budget on iPhone](docs/images/budget-ios.png) · [Calendar on Android](docs/images/calendar-android.png)

Wide tablet and desktop windows keep the sidebar and side-by-side venue cards.

## Get running

All six targets share the app version in [pubspec.yaml](pubspec.yaml) and the dependency versions in [pubspec.lock](pubspec.lock). Use **Flutter 3.50.3 and Dart 3.14.3** to match CI. See the [Flutter installation instructions](https://docs.flutter.dev/install) for a new machine. From the project root, run `flutter pub get --enforce-lockfile` and `flutter devices`.

### macOS and iOS

For a private native beta on both devices, follow the [TestFlight guide](docs/testflight.md) to build matching archives and invite a partner by email. Each installation still needs its own event invitation.

Install Xcode, complete its first launch, and install an iOS simulator runtime in Xcode Settings → Components. The Apple runners use Swift Package Manager. If you installed Flutter in the optional, untracked `.tooling/flutter` directory, set these variables in your shell before running Flutter commands.

```sh
export PATH="$PWD/.tooling/flutter/bin:$PATH"
export PUB_CACHE="$PWD/.tooling/pub-cache"
```

Run `flutter run -d macos` for development. To open a standalone local Mac build, use the following commands.

```sh
flutter build macos --release
open build/macos/Build/Products/Release/Everafter.app
```

To test on iOS, run `open -a Simulator` and then `flutter devices`. Use the simulator's name or ID with `flutter run -d`, for example `flutter run -d "iPhone 17 Pro"`. For a physical iPhone, add `DEVELOPMENT_TEAM = YOURTEAMID` to `ios/Flutter/Signing.local.xcconfig`, replacing `YOURTEAMID` with your Apple team ID. Git ignores this optional file. Open `ios/Runner.xcworkspace` in Xcode and verify the Runner target under **Signing & Capabilities**. Enable Developer Mode on the phone, connect it, and select it as the run destination. An unsigned build alone cannot be installed on an iPhone.

### Windows

Run `flutter run -d windows`. For a project-local SDK in PowerShell, set `$env:PUB_CACHE = "$PWD\.tooling\pub-cache"` and use `.\.tooling\flutter\bin\flutter.bat` in place of `flutter`. If Flutter cannot create plugin symlinks, enable Windows Developer Mode.

For a portable release, zip the entire `build/windows/x64/runner/Release` folder. Close Everafter, extract the new folder, and launch `everafter.exe` with its DLLs and data folder alongside it. Updates under the same Windows account keep the plan in `%APPDATA%\Everafter\plan.json`, separate from the portable ZIP.

### Web

Run `flutter run -d chrome` for development.

For a local web preview after compilation, run the following from the project root and open [the preview](http://127.0.0.1:8765/). Stop the server with Ctrl+C. The port can be changed by passing a different number to the script.

```sh
flutter build web --release --no-web-resources-cdn
dart tool/serve.dart 8765
```

## Build targets

| Target | Build command | Output or requirement |
| --- | --- | --- |
| Web | `flutter build web --release --no-web-resources-cdn` | Serve the contents of `build/web` from a static web host. |
| Windows x64 | `flutter build windows --release` | Build on Windows with Visual Studio C++ tooling. Distribute the entire Release directory. |
| macOS | `flutter build macos --release` | Targets macOS 12 and later. Use Xcode for signing and notarization before distribution. |
| Linux | `flutter build linux --release` | Build on Linux with GTK 3 development headers, clang, CMake, Ninja, and pkg-config. |
| Android | `flutter build apk --release` | Use JDK 21, Android SDK 36 and NDK 28.2.13676358. The APK in `build/app/outputs/flutter-apk` uses the debug signing key for local testing. Configure release signing before distribution. |
| iOS | `flutter build ios --release --no-codesign` | Targets iOS 15 and later. Compile on macOS with Xcode. Configure signing before device or App Store distribution. |

The [CI workflow](.github/workflows/check.yml) builds all six targets, runs the native planner test on the desktop runners and mobile simulators or emulators, and checks the web build in Chrome. It does not publish releases.

## Data and privacy

You can use Everafter without an account. Private events stay on this device. Shared events also have a copy on the configured host. The local event library contains access credentials, so keep the app’s storage private. On the web, reopen the same site address (including the port) in the same browser profile.

### Back up or move one event

1. Open the event and choose **Planner settings → Export plan file**. The dated JSON file includes personal information, notes, prices, venue photos and settings. Store it privately. It is unencrypted.
2. To keep a separate copy, create a new private event first. In **Planner settings → Import plan file**, select the file, review the name and counts, and choose **Replace plan**. Replacing a shared event also changes it for everyone after you confirm **Replace for everyone**.

Export each event you want to keep before uninstalling, clearing site data, or moving devices. Each export contains just that event and excludes host setup and live access. **Copy backup** and **Restore backup** remain available for text backups. Everafter does not sync with Google Calendar or send reminders.

## Verification

```sh
flutter analyze --no-pub
flutter test --no-pub
```

Run `flutter test --no-pub integration_test/planner_test.dart -d macos` to check native startup, all five tools, reopening the saved plan and editing a note in a separate in-memory plan. Substitute `windows`, `linux`, or the ID of a disposable simulator or emulator on its host. Use a test device without personal data because Flutter can uninstall the mobile app after the test.

After building the web release, run `node tool/check_web_guests.mjs` to verify guest entry, headcounts, CSV downloads and imports. Run `node tool/check_web_guest_reorder.mjs` to check mouse and touch dragging, exported order, and the order after reopening the planner. Run `node tool/check_web_spelling.mjs` for right-click corrections. These checks use temporary Chrome profiles and sample plans. Set `CHROME_EXECUTABLE` if Chrome is installed in a custom location.

Run `node tool/check_web_events.mjs` to verify that switching events preserves separate budgets and notes. Run `node tool/check_web_plan_files.mjs` to check single-event backups. Add `--upgrade-from=<previous-web-release-directory>` to check the same saved plan before and after updating the site.

Phone tests include rotation, keyboard insets, enlarged text, tab selection, accessibility labels, picker cancellation and recovery from failed writes. The tests also cover fixed and per-guest totals, estimate editing, duplication and deletion, backup round trips and invalid imports, storage errors, calendar navigation and overlap, recurring events, task completion, note editing and search, spelling suggestions, and phone and desktop navigation. Currency tests cover searching and starring currencies, screen reader selection, exchange rates, reopening a plan, and preserving original amounts when editing a converted estimate.

## Assets and source

- The English frequency dictionary comes from [SymSpell](https://github.com/wolfgarbe/SymSpell). Its license is bundled in `assets/spelling/LICENSE.txt`.
- Fraunces and DM Sans are bundled with their SIL Open Font Licenses in `assets/fonts`.
- Flutter draws the venue illustrations and flower mark. The launcher icon generator is in `tools/generate_icons.py`.
- Application code is in `lib/`. The shared models and persistence queue are in `lib/planner.dart`. The platform storage implementations are in `lib/storage/`.
