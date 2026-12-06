# Botwrangler iOS

Native UIKit client for iPhone and iPad. Pair it with a Botwrangler host and steer threads from your phone.

Android stays in [`apps/mobile`](../mobile/README.md). This target does not embed React Native, Hermes, or Nitro.

## Open in Xcode

Requires Xcode 16+ and iOS 18.

```bash
open apps/ios/Botwrangler.xcodeproj
```

Pick a simulator or a signed-in device, then Run.

| Configuration | Bundle ID | URL scheme | Display name |
| ------------- | --------- | ---------- | ------------ |
| Debug | `com.t3tools.t3code.dev` | `t3code-dev` | Botwrangler Dev |
| Release | `com.t3tools.t3code` | `t3code` | Botwrangler |

Debug and Release install side by side.

## Pair a host

1. Start a Botwrangler server (`t3`, desktop, or `vp run dev --share`).
2. Run `t3 pair` (or copy the `pairingUrl:` line from a shared dev server).
3. In the app, paste the URL, type host + code, scan the QR code, or open a `t3code://pair?pairingUrl=…` link.

Paired environments are stored in the Keychain. The app speaks the same orchestration protocol as the other clients: environment descriptor, token exchange (DPoP when the host asks for it), WebSocket ticket, then Effect RPC (`subscribeServerConfig`, `orchestration.subscribeShell`, `orchestration.subscribeThread`, `orchestration.dispatchCommand`, `orchestration.launchThread`).

## What this client covers

- Pairing and reconnecting to one or more hosts
- Thread list, search, archive, and stop
- Thread transcript with streaming assistant text
- New chat with project and model
- Forget / add machine in Settings

It does not yet port every React Native surface (diffs, inspector, attachments, voice, notifications). Those can land in this target without bringing JS back.

Store listings still point at the published app. Build this project when you want the UIKit client from source.
