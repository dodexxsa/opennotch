![opennotch: the top of your Mac's screen, made useful](docs/poster.png)

# opennotch

opennotch turns the top centre of your Mac's screen into a place for music, calendar, timers, files, tools and alerts. Move the pointer there and it opens. Move away and it closes.

It is free and open source. It works on Macs with and without a camera notch, on Apple silicon and Intel.

**[Download the installer (DMG)](https://github.com/dodexxsa/opennotch/releases/latest/download/opennotch.dmg)** · needs macOS 26 or later

## Install

1. Open `opennotch.dmg` and drag **opennotch** into **Applications**.
2. Open it from Applications. macOS says it cannot check the app, because it is not notarized (that needs a paid Apple developer account). Click **Done**.
3. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to opennotch. You do this once.
4. Go through the setup. Every step can be skipped, and every choice can be changed later.

opennotch never appears in the Dock. To reach its settings, open the notch and click the gear, or open the app again.

If you would rather not trust a download, [build it yourself](#build-it-yourself). It takes one command.

## What it does

![Pages: music, timer, tools, Claude Code, calendar, downloads, to-dos and clipboard](docs/pages.png)

| | |
|---|---|
| **Music** | Spotify, Apple Music, browsers, other players and your Jellyfin server, with synced lyrics |
| **Player buttons** | Like, suggest less, ±15 seconds, player volume, copy link, show in the player. Each player gets the ones it supports |
| **Timer and focus** | A ruler you drag, with the time left in the closed notch, and work/break rounds |
| **Calendar and to-dos** | Add, move and delete events. Meetings announce themselves with a Join button. To-dos use Apple Reminders |
| **Files** | A shelf that keeps what you drop, with AirDrop and LocalSend beside it |
| **Clipboard** | History with search and pins, kept in memory only. Passwords from password managers are skipped |
| **Tools** | Calculator with units and currency, translation on your Mac, colour picker, text from images, screen recording |
| **Converter** | Pictures, documents, sound, video, data and archives |
| **Downloads** | Progress from any browser, Steam, and apps with a progress bar such as DaVinci Resolve |
| **Claude Code** | Follow every session, get told each time it finishes, and see your usage limits |
| **Window snapping** | Drag a window to the notch and drop it on a layout, or use the keyboard |
| **Alerts** | Volume, brightness, battery, Bluetooth, drives, rain, camera and microphone |
| **Custom notifications** | Write your own, with an icon or emoji, colour, size, sound and button. They appear at a time, again and again, when an app opens, at a battery level, or from Shortcuts |
| **More** | Notes with Obsidian, app launcher, quick switches, keep awake, Mac stats, camera mirror, weather |
| **Notchi** | A small pet that dances to your music and worries about your battery |

Every one of these can be switched off. Off means nothing of it runs.

## Make it yours

Ten looks to start from, and every detail of them can be changed: background, colours, shape, letters, animation and size.

![Ten looks](docs/looks.png)

Pop-ups come in eight styles, and each kind of alert can have its own.

![Eight pop-up styles](docs/popups.png)

Make your own notifications under **Settings › Custom notifications**. To show one from the Shortcuts app, copy its link there and use the action **Open URLs**.

![Custom notifications](docs/notifications.png)

The lock screen has its own editor. Choose what shows, then drag, resize and recolour each piece.

![Lock screen](docs/lock.png)

Star the pages you use most and they stay in the bar at the top. The rest are behind **All**, or you can show every page in the bar.

![All pages](docs/all-pages.png)

- **Modes** such as Gaming, Work, Movie and Sleep each hold their own look, pages and alerts. They can switch by app, time, Wi-Fi or power.
- **Closed notch:** choose what you see on the left and right before opening it.
- **Sizes:** the whole notch, each page, each pop-up and each lock screen piece.
- **Share:** export your settings to one `.opennotch` file. Notes, clipboard, custom notifications, sign-ins and keys are never in it.
- **Languages:** English, Georgian, Spanish, German and French. The translations have not been checked by native speakers yet, so corrections are welcome in [`Resources`](Resources).

## The Spotify heart

Spotify's Mac app has no way for other apps to like a song, so the heart uses your Spotify account. Spotify requires Premium for this. You set it up once:

1. Create an app on [Spotify's developer page](https://developer.spotify.com/dashboard) and choose **Web API**.
2. Enter `opennotch://spotify` as its Redirect URI.
3. Copy its Client ID into **opennotch Settings › Music** and click **Connect Spotify**.

You sign in on Spotify's own page. opennotch may only read and change your Liked Songs. Apple Music and Jellyfin favourites need no extra setup beyond their normal access.

## Permissions

All of these are optional. What you skip stays off.

| Permission | Used for |
|---|---|
| Accessibility | Volume and brightness pop-ups, window snapping, progress bars of apps |
| Automation | Spotify and Apple Music |
| Calendar, Reminders | Events and to-dos |
| Location | Weather and rain alerts |
| Bluetooth | Connected devices |
| Downloads folder | Download progress |
| Screen recording | Recording the screen and reading text from it |
| Camera, Microphone | The mirror, and your voice in recordings |

## Privacy

There is no account, no tracking and no server of ours. opennotch talks to:

- [Open-Meteo](https://open-meteo.com) for weather, with a position rounded to about one kilometre, and Apple for the name of the place
- [LRCLIB](https://lrclib.net) for lyrics, with the title and artist of the song
- [Coinbase](https://www.coinbase.com) and [ExchangeRate-API](https://www.exchangerate-api.com) for currency rates
- Spotify, only if you connect it
- your own Jellyfin server, only if you add it

## Limits

- The Mac keeps its own green and orange camera and microphone dots.
- macOS does not tell apps when another app uses your location, so there is no alert for that.
- The camera alert cannot name the app that uses the camera.
- Apple's own clock and password field on the lock screen cannot be moved. Drawing there relies on private macOS functions, so a macOS update may break it.
- Translation covers the languages Apple offers, which do not include Georgian.
- Typing events in plain words ("Lunch tomorrow 13:00") understands English best.
- MP3, OGG, WEBM, MKV and AVI need the free tool [ffmpeg](https://ffmpeg.org).

## Build it yourself

You need macOS 26 or later and Apple's Command Line Tools. Xcode is not needed.

```bash
xcode-select --install
git clone https://github.com/dodexxsa/opennotch.git
cd opennotch
./build.sh
cp -R Build/opennotch.app /Applications/
open /Applications/opennotch.app
```

`./build.sh release` builds for Intel and Apple silicon and makes the DMG.

If you have an Apple Development certificate, the build uses it, and macOS remembers your permissions between builds. Without one, macOS asks again after each build.

### Checks

```bash
Checks/run.sh logic                 # logic and file conversions
Checks/run.sh stress                # opens and changes everything for 45 seconds
Checks/run.sh pictures out          # draws every page, look and setting
```

They run in a temporary copy and leave your own settings alone.

### Where things are

| Folder | Holds |
|---|---|
| `Sources/opennotch/Notch` | The window, its shape and the closed notch |
| `Sources/opennotch/Services` | Music, calendar, downloads, Claude Code and other things it follows |
| `Sources/opennotch/Tools` | Calculator, converter, notes, recorder |
| `Sources/opennotch/LockScreen` | Everything on the lock screen |
| `Sources/opennotch/App` | Settings, setup and start |
| `Resources` | Texts in all languages and the icon |

## Licence

[MIT](LICENSE). opennotch is not connected to Apple, Spotify, Anthropic, Valve or Jellyfin; their names belong to them.
