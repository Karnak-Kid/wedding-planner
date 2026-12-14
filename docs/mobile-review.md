# Everafter on iOS and Android

The review covered comparing venues, checking upcoming commitments, taking notes and building a guest list. Both phone apps use the same plan and backup format. Each device saves its own local event library. [Shared events](sharing.md) also sync with invited devices.

| iPhone budget | Android calendar |
| --- | --- |
| <img src="images/budget-ios.png" alt="Projected total, venue strip and first two costs on iPhone" width="300"> | <img src="images/calendar-android.png" alt="Weekly date strip, today’s agenda and upcoming entries on Android" width="300"> |

## What changed

| Area | Friction on a phone | Current behavior |
| --- | --- | --- |
| Navigation | The workspace header and controls took space from the plan. | A compact header shows save status and settings. Tabs retain position. A second tap scrolls the current tool to the top. |
| Events | Switching plans required replacing the current one. | **My events** opens a list with actions to create or join an event. The person-plus icon opens sharing and access controls. |
| Budget | Reading costs required scrolling past every venue. | The total, target and progress sit above one horizontal row of venues. Swiping browses. Tapping selects. A menu also provides direct access to any venue. |
| Calendar | The full month pushed the selected day out of view. | Week opens with the selected agenda and upcoming entries. Swipes move by the current interval. Day includes hourly slots and Month gives an overview. |
| To-dos and notes | Multi-column cards and descriptions crowded the first screen. | Grouped rows expose due dates, completion and note previews. Filters show task counts. Search matches the note title and body. |
| Guests | File operations competed with adding and finding guests. | The primary action adds a guest. A separate menu holds CSV actions. Side and attendance filters work alongside search and touch reordering. |
| Editing | A keyboard could hide actions or interrupt search. | Full-screen forms keep the save action in the top bar. The form scrolls independently and a drag dismisses the keyboard. |
| Recovery | File actions and destructive actions were easy to confuse. | Settings groups file operations, previews replacements and separates the reset action. Failed writes preserve the existing plan during replacement or reset. |

## Platform choices

iPhone uses Cupertino tabs, sliding selectors, search fields, action sheets and wheel pickers. A date or time selection takes effect on Done. Android uses Material navigation, segmented buttons, menus and date and time dialogs. Android Back first dismisses an open editor and then returns from a secondary tab to Budget.

Phone layouts stay in place in landscape and apply in mobile browsers. Wide tablets keep the sidebar. Narrow split-screen windows switch to bottom tabs. Desktop browsers keep the desktop layout.

## Verification

- The [native integration tests](../integration_test/planner_test.dart) launch the planner, navigate all five tabs and reload the saved snapshot. A separate in-memory plan exercises writing and reopening a note. These ran on an iPhone 17 simulator with iOS 26.3, an Android API 36 emulator and macOS.
- [Navigation tests](../test/phone_navigation_test.dart) cover narrow screens, rotation, keyboard insets, draft preservation during tablet resizing, tab reselection, Android Back, failed saves and retry. The feature tests cover touch input, selection, editing, large text and confirmations.
- The weekly calendar checks include labeled tap targets at 360 logical pixels wide. Below 336 logical pixels on Android, seven equal date cells share the full available width. At 320 they are about 46 dp wide. The date heading opens a separate picker.
- The screenshots above use the sample plan. The optimized Android APK uses the project's debug signing key. The iOS device build is unsigned. Physical-device checks for VoiceOver and TalkBack, real photo and file providers, and signed distribution remain outstanding.
