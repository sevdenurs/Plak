# Security

**English** · [Türkçe](SECURITY.tr.md)

## Reporting a vulnerability

If you find a security issue, please don't open a public issue. Report it privately via **Security → Report a vulnerability** on this repository instead. If you can, include steps to reproduce it and the affected version.

Security fixes always go into the latest release.

## What does the app access?

| What | Why | Scope |
|---|---|---|
| **Automation (Apple Events)**: Spotify, Music | Read the current track; play/pause/next/previous | Only these two apps. macOS asks for permission separately for each. |
| **Local network**: `127.0.0.1:26538` | YouTube Music (th-ch) API | The address is hard-coded and can't be changed. Requests are only made while the YouTube Music app is open. No proxy is used. |
| **Internet**: artwork | Download Spotify / YouTube artwork | `https` only. Only `scdn.co`, `spotifycdn.com`, `googleusercontent.com`, `ytimg.com`, `ggpht.com`. No cookies or cache are kept. |
| **Files**: `~/Library/Application Support/Plak/` | State and artwork shared with the widget | The folder is created with `0700` permissions. The widget can only read it. |
| **Preferences**: `local.plak.app` | Source choice, YouTube Music access token | Not accessible to the widget. |

The app sends data nowhere else. There's no analytics, crash reporting or update checking.

## Safeguards

- **Hardened Runtime** is on. Release builds don't have `get-task-allow`, so another process can't attach a debugger to inject code and take over the app's Automation permissions.
- **The widget is sandboxed.** Its only privilege is read-only access to the shared folder.
- **No AppleScript injection.** Scripts are constants in the code; no data from the music app or anywhere else is ever inserted into a script.
- **Artwork downloads:**
  - Only https and allow-listed domains are accepted (`file:`, `data:` and local addresses are rejected).
  - Redirects are checked against the same rules.
  - At most 10 MB is downloaded.
  - Only JPEG/PNG/WebP/HEIC are decoded, up to 50 megapixels (against image bombs). The image is scaled down to 360 pixels and written back out as JPEG.
- **The state file is validated.** The widget only accepts artwork file names of the form `artwork-XXXXXXXX.jpg`, so paths can't leave the folder. File sizes are capped.
- **Widget → app commands** (Darwin notifications) can only play/pause/next/previous and are rate-limited.
- **The URL scheme** (`plak://`) recognizes only two harmless commands: bring the music app to the front and launch the helper. Everything else is ignored.
- **YouTube Music:**
  - The access token is only requested when the user clicks "Connect" and approves it in YouTube Music.
  - The token format is validated; no unchecked data is written into HTTP headers.
  - Responses are capped at 1 MB.

## Known limits (threat model)

These are either by design or can't be solved with what macOS offers:

- **A malicious app running under the same user account** can write to the shared folder and so show a fake song title in the widget. It can also send Darwin notifications to play/pause/next/previous. It can't do more than that: the widget only reads, and the app only recognizes these four commands.
- **The YouTube Music access token** is stored in plain text in the app's preferences. It can only be used to control playback in YouTube Music. The th-ch app itself keeps the secret it signs tokens with in plain text in its own settings file, so Keychain wouldn't add any protection. For copies built from source, Keychain would also ask for a password after every update.
- **The th-ch API server listens on `0.0.0.0` by default**, so it's open to the local network. It also sends CORS headers that let any web page access it. That's why the `Hostname = 127.0.0.1` and `Authorize at first request` settings in the README matter. This is how the th-ch app behaves; Plak can't change it.

## Adding a new music source

- Don't insert outside data into scripts. Use constant text (`AppleScriptSource.send` takes a `StaticString` for this reason).
- Give a source-specific, as-narrow-as-possible list of domains for artwork URLs and use `ArtworkStore.download`.
- If you need a network connection, use only `https` or `127.0.0.1`. Cap the response size.
- Don't send AppleScript to an app that isn't running; AppleScript launches the app by itself.
