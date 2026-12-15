# Share an event in Everafter

Your **My events** list belongs to your device. Each event has a separate budget, calendar, to-dos, notes and guest list. Sharing one event leaves the others private. You can give someone the app without giving them your data.

## Invite your partner

1. Open **My events** and select the event. For a blank plan, choose **New event**, enter a name and choose **Create event**.
2. Choose **Share event** or the person-plus icon on a phone. Check the host shown on your Mac. If prompted, enter the private **Host setup code** from your [host setup](#set-up-your-own-cloudflare-host). Enter a recognizable **Device name** and choose **Start sharing**. This device becomes the owner.
3. In **Manage access**, choose **Create invite → Copy invite code**. Send the entire `EV1.` code privately. Anyone who uses it first can read and edit the whole event. Keep the `EA1.` host setup code to yourself.
4. Your partner opens **My events → Join event**, pastes the invite code, enters a device name and chooses **Join event**. Only accept invitations from someone you trust.
5. Check **Devices with access** together. Names are labels people choose themselves. Try adding a to-do on one device and marking it complete on the other.

Each invite works once and expires after 15 minutes. Create a separate invite for each phone or computer. Only one unused invite can exist per event. **Replace invite** or **Cancel invite** invalidates the previous code.

## Use the web app on a phone

If your host includes the web app, send your partner the site address and a fresh invitation. The address alone opens Everafter with a sample plan. On iPhone, open the address in Safari and use **Share → Add to Home Screen**. Launch Everafter from the new icon **before** redeeming the invitation. On Android you can use the browser menu to add it to your Home screen. Choose **My events → Join event** and paste the code.

Keep using the same icon or browser profile. A different browser or a fresh install may need its own invitation. Avoid private browsing sessions for an event you want to keep. If your phone has the native app installed, you can join there directly.

## See who has an event open

Open a shared event and tap the initials beside its sync status. **Active now** lists the devices currently viewing that event and updates while the panel is open. Both owners and editors can see the list. **You** marks your current device. Owners can also see **Active now** beside devices in **Manage access**.

| Shared event on a phone | Active now |
| --- | --- |
| <img src="images/active-event.png" alt="Two overlapping initials next to the cloud icon in a sample event" width="265"> | <img src="images/active-now.png" alt="The same event with the list of two active devices open" width="265"> |

Choose a recognizable device name such as “Sam’s phone” when sharing or joining. Each device has its own name, so the same person can appear twice if they open the event on two devices. Multiple tabs using the same membership count once.

Switching events or hiding the app ends that window’s session. A device that loses its connection or closes unexpectedly may stay visible for up to 45 seconds. **Active now** means the event is open on screen. Everafter does not track typing, record an activity history or include presence in backups. Older versions can still sync edits. Update or reload the app on each device for it to appear in the list.

## Edit together

The Cloudflare host stays available when the owner's Mac is asleep or off. Both devices can connect over the internet without a VPN. Keep the app open to see saved changes. An open form can delay incoming edits until you close it.

You can compare different wedding options at the same time. Your open tab, cursor and selected option stay on your device. If someone removes the option you were viewing, Everafter opens the first remaining option. Choosing a quote or changing the order of options or line items updates the shared event.

Each device has its own display currency, favorites and custom exchange rates. You can view the budget in euros while your partner uses dollars. When you edit an amount, Everafter converts it to the event’s original currency before syncing it. Each device then displays the saved price using its own rate.

Reload the website or update the app on each device for the new controls. Older app versions send view preferences with edits. The updated host keeps those preferences separate for each device and removes them when that device leaves or loses access.

| Status | What to do |
| --- | --- |
| **Live** | Keep editing. Saved changes sync automatically. |
| **Offline** or **Changes pending** | Edits stay on this device until it reconnects. The app retries automatically. You can also choose **Manage access → Retry sync** when offline. |
| **Review changes** | Independent changes usually merge. If edits conflict, **Keep both versions** saves your version as a separate private event and opens the shared version. Copy over any details you want to keep. **Discard local changes** accepts the shared version. |
| **Access ended** | The event is locked. Choose another event or ask the owner for a fresh invitation. Rejoining replaces the locked copy, including any unsynced changes. |

Under **Manage access**, the owner can remove an editor from **Devices with access** or choose **Stop sharing** to delete the hosted event and keep a private copy on the owner’s device. Removing access stops future updates. It cannot erase copies already saved by others. Editors can choose **Leave event** to remove their copy, including unsynced changes.

## Protect your data

- The host stores the full shared event, including photos, prices, guests and notes. HTTPS protects transfers. The host operator can read stored data because events have no end-to-end encryption. The server accepts requests up to 16 MiB, including the whole event and its encoded photos.
- Access belongs to each installation or browser profile. Protect the app’s storage, which contains credentials. Share an [exported plan file](../README.md#back-up-or-move-one-event) only if you want someone to have a permanent, unencrypted copy.
- A plan export restores the contents only. The setup code lets you create shared events and cannot recover ownership of an existing event. To change owner devices, ask everyone to finish editing and wait for **Live**. Stop sharing on the old device, then export its private copy. Import it into a new private event on the new device, start sharing there and invite editors again.

## Set up your own Cloudflare host

Only a host operator needs these steps. A configured Mac can start sharing immediately. Editors need just the app and an invite.

### Verify locally

From the project root, use Node.js 24 or later, npm and OpenSSL. Run the Flutter tests after [setting up Flutter](../README.md#get-running).

```sh
npm install --prefix .tooling/cloud --no-save wrangler@4.173.1
export EVERAFTER_WRANGLER="$PWD/.tooling/cloud/node_modules/.bin/wrangler"
node --test server/*.test.mjs
flutter test --no-pub test/event_merge_test.dart test/event_picker_test.dart test/event_sync_test.dart
```

The server tests use disposable local storage. [server.mjs](../server/server.mjs) runs a loopback HTTPS fixture. Setting `EVERAFTER_WRANGLER` also runs the production Worker locally. These tests need no Cloudflare account.

### Deploy and verify the live service

For a new service, use the same shell and your own Cloudflare account. The [deployment helper](../server/deploy.mjs) publishes an internet-facing [Worker](../server/cloud/worker.mjs) with one SQLite-backed Durable Object. Wrangler may register a `workers.dev` subdomain on first deployment. Each device needs its own event credential to read or edit an event.

```sh
"$EVERAFTER_WRANGLER" login
node server/deploy.mjs
node server/smoke.mjs
flutter test --no-pub tool/check_cloud_test.dart
```

Keep `~/.everafter-cloud/` private and back it up securely. It contains the Worker name, the creation key in `secrets.json` and the owner setup code in `host-code.txt`. The helper reuses these files for updates and sets `EVERAFTER_CREATE_KEY` as a Worker secret. Keep them out of source control, app bundles and messages.

The [live check](../server/smoke.mjs) creates a temporary event, verifies unauthorized requests are rejected, tests a single-use invite, edits in both directions and revocation, then deletes the event. If a new subdomain is still waiting for DNS or its TLS certificate, wait and rerun `node server/smoke.mjs` with certificate checks enabled.

Enter the contents of `host-code.txt` in **Share event** on the owner device. To configure a Mac before its first launch or when upgrading a single plan, place that file with permissions `0600` next to `plan.json` in the app container’s `Library/Application Support/Everafter/` directory. For an existing multi-event library, use the setup field in the app.

### Publish or update the web app

After the first API deployment, you can publish the client on the same address. This serves the files in `build/web` publicly, so keep this directory limited to the Flutter build. The helper checks for the private setup key and sets `EVERAFTER_ORIGIN` to the exact address of the existing Worker. The live browser check requires Chrome and uses a temporary profile and synthetic event.

```sh
flutter build web --release --no-web-resources-cdn
node server/deploy.mjs --web
node server/smoke.mjs --web
```

Use these same commands for future updates of a host with the website enabled. The public app needs no setup key. The site allows browser connections to its own event host. Native clients can use invitations from another trusted host.
