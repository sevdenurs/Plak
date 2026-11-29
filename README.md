# Plak

**English** · [Türkçe](README.tr.md)

A free, open-source macOS desktop widget that shows what's playing in Spotify, Apple Music or YouTube Music: artwork, song and artist, a live progress bar, and previous / play-pause / next controls.

*Plak* is Turkish for "vinyl record". The app speaks English and Turkish.

**[Website](https://sevdenurs.github.io/Plak/) · [Download](https://github.com/sevdenurs/Plak/releases/latest/download/Plak.zip)**

Requires macOS 14 (Sonoma) or later and at least one of:

| App | How Plak connects | Extra setup |
|---|---|---|
| **Spotify** (desktop) | AppleScript | None |
| **Apple Music** (Music) | AppleScript | None |
| **YouTube Music** | Local API of the th-ch/youtube-music app | [See below](#youtube-music-setup) |

If more than one is open, Plak shows **whichever is playing**. You can pin it to a single app with the **Source** picker in the menu.

## Install

### Download (easiest)

**[Download Plak.zip](https://github.com/sevdenurs/Plak/releases/latest/download/Plak.zip)**, unzip it and drag `Plak` into your **Applications** folder. There's a step-by-step guide on the website: https://sevdenurs.github.io/Plak/

### Build from source

Requires Xcode.

```bash
git clone https://github.com/sevdenurs/Plak.git
cd Plak
./build.sh
```

This builds the app, installs it as `~/Applications/Plak.app` and launches it. A ♪ icon appears in the menu bar.

> For maintainers: release builds are made with `scripts/release.sh` (the setup it needs is described at the top of the script).

### Then

- If macOS asks whether Plak may control Spotify (or Music), click **Allow**. It asks separately for each app.
- To add the widget, right-click the desktop → **Edit Widgets…** → search for **Plak** → drag the medium (or small) widget onto the desktop.

## Language

Plak follows your Mac's language: Turkish if Turkish is your preferred language, English otherwise. To choose a language for Plak only: **System Settings → General → Language & Region → Applications → +** → Plak.

Want Plak in your language? Translations live in [`Shared/Localizable.xcstrings`](Shared/Localizable.xcstrings) (app and widget) and [`App/InfoPlist.xcstrings`](App/InfoPlist.xcstrings) (permission prompt). Open them in Xcode, add your language, add its code to `LANGUAGES` in [`Tests/check_strings.py`](Tests/check_strings.py) and send a pull request. `./Tests/run.sh` checks that no translation is missing.

## YouTube Music setup

There's no official YouTube Music app for Mac. Plak talks to the **API Server** plugin of the open-source [YouTube Music desktop app](https://github.com/th-ch/youtube-music) (th-ch).

1. Install and open [th-ch/youtube-music](https://github.com/th-ch/youtube-music/releases).
2. In the app's menu, enable **Plugins → API Server [Beta]**.
3. **Important, for security:** in the same submenu, set:
   - **Hostname** → `127.0.0.1`
     The default is `0.0.0.0`, which opens the API to everyone on the same Wi-Fi. `127.0.0.1` only allows access from this Mac.
   - **Authorization strategy** → **Authorize at first request**
     Don't choose **No authorization**. With it, any app on your Mac, even a web page open in your browser, can control YouTube Music.
4. In Plak's menu, click **Connect** under **YouTube Music: permission needed**.
5. YouTube Music asks *"Allow plak (127.0.0.1) to access the API?"* → **Allow**.

The default port is `26538`. If you changed it, tell Plak:

```bash
defaults write local.plak.app youtubeMusicPort -int 26539
```

To disconnect, choose **Disconnect** in the menu. This deletes Plak's access token. To revoke access on the YouTube Music side too, remove `plak` from the `authorizedClients` list in the API Server section of that app's settings file (`~/Library/Application Support/YouTube Music/config.json`).

## How it works

- **Helper app** (`App/`): runs in the menu bar.
  - Listens for the "playback state changed" notifications that Spotify and Music post, and reads the track info with AppleScript.
  - Polls the local API (127.0.0.1) while YouTube Music is open.
  - Downloads and downsizes the artwork, writes everything to `~/Library/Application Support/Plak/`, then refreshes the widget.
- **Widget** (`Widget/`): runs in a sandbox and only reads that folder. Its buttons send Darwin notifications to the helper app, which controls the music app.
- If the helper isn't running, the widget shows "Plak is closed – Click to open". As long as **Launch at login** is on in the menu (the default), it starts by itself when you log in.

See [SECURITY.md](SECURITY.md) for what the app accesses, which network connections it makes and how it protects you.

## Development

```bash
./build.sh --no-install   # build only (build/Release/Plak.app)
./Tests/run.sh            # translation check, security and YouTube Music integration tests
```

The tests don't launch the app or touch your music apps. For YouTube Music they start a fake server on 127.0.0.1.

## Known issues

- **The app bundle name must be ASCII** (`Plak.app`). With a name containing letters like Ş, Ç or Ü (e.g. `Şarkı.app`), macOS can't load the widget and it doesn't show up in the widget gallery (Unicode NFC/NFD mismatch).
- macOS may limit how often background apps refresh widgets. The progress bar and times keep moving live either way.
- For some Apple Music songs that aren't in your library (streamed only), the Music app doesn't hand the artwork to AppleScript. A note icon is shown instead.
- YouTube Music playing in a browser (music.youtube.com) isn't supported. It would require turning on "Allow JavaScript from Apple Events" in the browser, which lets any app run code in all of your open tabs (your bank included). The system service needed to see every app (MediaRemote) has also been closed to third-party apps since macOS 15.4.

## Uninstall

Choose **Quit** in the menu, then:

```bash
rm -rf ~/Applications/Plak.app "$HOME/Library/Application Support/Plak"
defaults delete local.plak.app   # preferences and YouTube Music access token
```

## License

[MIT](LICENSE)

Spotify, Apple Music and YouTube Music are trademarks of their respective owners. This project is not affiliated with them.
