# Omnispeak for iOS 6

Commander Keen 4, 5 and 6 on 32-bit iOS 6 devices, using the open-source
[Omnispeak](https://github.com/sulix/omnispeak) engine. This repository is a
**builder**: it fetches Omnispeak, cross-compiles it with Theos and SDL 2.0.3,
and packages it as a `.deb` for jailbroken iOS 6 devices.

> **No game data is included.** You need your own copy of Commander Keen
> (EGA versions). See [Game data](#game-data).

## Features

- Runs Keen 4, Keen 5, Keen 6 v1.4 and Keen 6 v1.5 natively (armv7 and armv7s).
- Native UIKit launcher with a card for each episode and an error window that
  names exactly which files are missing and where to put them.
- Generated pixel-art banners, or your own screenshots.
- On-screen gamepad: D-pad, Jump, Pogo, Fire, Menu, Status, quick save, quick
  load and a **Y** button for yes/no prompts such as the quit window.
- Full-screen layout on 4-inch devices (controls sit at the real screen edges).
- Detects Keen 6 data of the wrong version before it crashes the game.
- Saves and configuration stay next to the game data.

## Requirements

Build machine (Linux):

| Tool | Used for |
|---|---|
| [Theos](https://theos.dev) with `$THEOS` set | cross-compiling and packaging |
| iPhoneOS 6.1 SDK in `$THEOS/sdks/iPhoneOS6.1.sdk` | headers and libraries |
| `git`, `curl`, `make`, `tar` | fetching and building |
| `python3`, `perl` | generated resources and the SDL patch |
| ImageMagick (`convert`) or Python Pillow | Home Screen icons (optional, icons are skipped without them) |

Device: iOS 6.0 or later, 32-bit (armv7 / armv7s), jailbroken. Developed on
iOS 6.1.3 on an iPad mini and a 4-inch (1136×640) device.

## Game data

Omnispeak needs files from the original game **and** its own data files. Both
go in one folder per episode, under `/var/mobile/Documents/Omnispeak/` on the
device.

| Folder | Game |
|---|---|
| `keen4` | Keen 4: Secret of the Oracle, v1.4 EGA |
| `keen5` | Keen 5: The Armageddon Machine, v1.4 EGA |
| `keen6e14` | Keen 6: Aliens Ate My Babysitter!, v1.4 EGA |
| `keen6e15` | Keen 6, v1.5 EGA |

Each folder needs these files (`n` is 4, 5 or 6):

- From your copy of the game: `GAMEMAPS.CKn`, `EGAGRAPH.CKn`, `AUDIO.CKn`
- From Omnispeak (upstream's `data/` folder): `EPISODE`, `ACTION`, `STRINGS`,
  `GFXINFOE`, `TILEINFO`, `AUDINFOE`, `AUDIODCT`, `AUDIOHHD`, `EGADICT`,
  `EGAHEAD`, `GFXCHUNK` and `MAPHEAD`, all with the `.CKn` extension

Only the EGA v1.4 releases of Keen 4, 5 and 6, and Keen 6 v1.5, are supported.
The Steam and GOG releases are v1.4. CGA versions, v1.0, FormGen / GT
Interactive releases and the id Anthology version of Keen 6 are not supported
and crash. Keen 6 shows its version on the start-up screen. The v1.4 and v1.5
`EGAGRAPH.CK6` files are 464726 and 464662 bytes.

The shareware release of Keen 4 v1.4 EGA is available from
<https://davidgow.net/keen/4keen14.zip>.

### Packaging the data into the .deb

The build packages whatever is in `./data` (next to the `Makefile`) and installs
it on the device under `/var/mobile/Documents/Omnispeak/`. Nothing is taken from
`omnispeak/data` automatically, and nothing is stored inside `Omnispeak.app`.

```
data/
├── keen4/      Omnispeak files + GAMEMAPS/EGAGRAPH/AUDIO.CK4
├── keen5/
├── keen6e14/
└── keen6e15/
```

To start from upstream's files, run this once after the first build has cloned
Omnispeak, then add your own game files to each folder:

```
cp -Rn omnispeak/data/. data/
```

`./data` is ignored by git. Do not commit or share packages that contain game files.
You can also copy files to the device later, for example over SSH.

## Building

```
export THEOS=~/theos
./port_omnispeak_ios6.sh
```

The script clones Omnispeak, downloads and cross-builds SDL 2.0.3, generates
`omnispeak_sources.mk`, icons and the launch image, builds with Theos and writes
the packages to `packages/`:

- `com.omnispeak.keen_<version>_iphoneos-arm.deb`: install this one.
- `Omnispeak-<version>-ios6.ipa`: runs sandboxed and cannot reach
  `/var/mobile/Documents/Omnispeak`, so it is not useful for playing.

### Script commands

| Command | Effect |
|---|---|
| `./port_omnispeak_ios6.sh` | build (default) |
| `./port_omnispeak_ios6.sh pin` | save the current `omnispeak/` commit in `omnispeak.pin` |
| `./port_omnispeak_ios6.sh clean` | remove build output and generated files |
| `./port_omnispeak_ios6.sh distclean` | also remove the upstream clone, SDL sources and the cross-built SDL |
| `./port_omnispeak_ios6.sh help` | list the commands |

`clean` and `distclean` never touch `data/`, `ios6_port/` or other source files.

### Pinning upstream

Once a build works, run `./port_omnispeak_ios6.sh pin` and commit
`omnispeak.pin`. Later builds fetch exactly that commit, and the script refuses
to build when `omnispeak/` is at a different commit than the pin. Run
`distclean` after changing the pin.

`OMNISPEAK_REF=<commit, tag or branch>` overrides the pin for a single build.
`REPO_URL` overrides the upstream repository.

## Installing

Copy the `.deb` to the device and install it:

```
dpkg -i com.omnispeak.keen_*.deb
```

The package installs the app to `/Applications/Omnispeak.app`, installs the
contents of `./data` into `/var/mobile/Documents/Omnispeak/`, makes that folder
owned by `mobile`, and moves loose `GAMEMAPS`, `EGAGRAPH` and `AUDIO` files for
Keen 4 and 5 from older locations into `keen4` and `keen5`. Keen 6 files are never moved,
because v1.4 and v1.5 can't be told apart; put them in `keen6e14` or
`keen6e15` yourself. It also refreshes the icon cache.

## Using the app

### Launcher

The launcher shows four cards: Keen 4, Keen 5, Keen 6 v1.4 and Keen 6 v1.5.
It checks only those four folders, so it opens instantly.

- **LAUNCH >**: all 15 files are present.
- **MISSING >**: tap the card to see the folder and the missing files, split into
  game files you have to copy and Omnispeak files you should reinstall.
- **CHECK >** (Keen 6 only): your `EGAGRAPH.CK6` does not match the data in that
  folder. The message says which version your files are and where they belong.
  **Launch Anyway** is available if the check is wrong for your release.

A card is checked again when you tap it, so files you copy while the launcher is
open are picked up. **Data Info** lists the folders and the result for each
episode.

Banners are drawn in code. To use your own image, save a PNG or JPG as
`/var/mobile/Documents/Omnispeak/banners/<folder>.png` (for example `keen4.png`)
or as `<folder>/banner.png`. A wide image, around 520×210, works well.

### Controls

| Control | Key sent |
|---|---|
| D-pad (left) | Arrow keys |
| Jump | Ctrl |
| Pogo | Alt |
| Fire | Space |
| Menu | Esc |
| Status | Enter |
| F5 / F9 | Quick save / quick load |
| Y | Y (confirms yes/no prompts, including the quit window) |

Gestures: double-tap near the top of the screen for Menu, and swipe down with
two fingers for Status. In prompts, Pogo also answers No.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| Keen 6 stops with `MM_GetPtr: Out of Memory!` | Your Keen 6 files do not match the data folder. Check the version window the launcher shows, then use `keen6e14` or `keen6e15`. Unsupported releases cause the same error. |
| Launcher says files are missing | Copy the files named in the error window into the folder it shows. Names are matched ignoring case. |
| The game crashes right after launching | Send `omnispeak.log`, written to the episode folder (for example `.../Omnispeak/keen4/`). It records the paths and Omnispeak's own startup messages. |
| Controls sit in the middle of a 4-inch screen | The app has no `Default-568h@2x.png`, so iOS letterboxes it. The build generates one; rebuild and reinstall. |
| Buttons occasionally miss taps | Fixed in this builder. Make sure you are on the current build. |
| `omnispeak/ is at ... but omnispeak.pin says ...` | The upstream checkout differs from the pin. Run `distclean` and build again, or run `pin` to accept the checkout. |

## How it works

- `SDL_main` (in `ios6_port/ck_ios6_bridge.m`) shows the launcher, then calls
  Omnispeak's renamed `omnispeak_main` with `/GAMEPATH`, `/USERPATH`,
  `/FULLSCREEN` and `/EPISODE`. Both paths point to the episode folder.
- The build script renames upstream's `main` to `omnispeak_main`. This is the
  only change it makes to Omnispeak's own source.
- SDL 2.0.3's `SDL_setenv()` crashes in libc when given a NULL value, which
  Omnispeak does during audio start-up. The script patches SDL's source with a
  NULL guard before building it.
- Keen 6 v1.4 and v1.5 are told apart by the end offset stored in each version's
  `EGAHEAD.CK6`, which equals the size of its `EGAGRAPH.CK6`.

## Repository layout

```
.
├── port_omnispeak_ios6.sh   build script: fetch, cross-build, package
├── Makefile                 Theos application project
├── control                  Cydia package metadata
├── postinst                 creates and fixes the data folder on install
├── entitlements.plist
├── Resources/Info.plist     app metadata (icons are generated)
├── ios6_port/
│   ├── ck_ios6_bridge.m           SDL_main entry point
│   ├── CKEpisodeLauncher.m/.h     launcher and error windows
│   └── CKVirtualGamepadOverlay.m/.h   on-screen controls
├── data/                    your game data (not committed)
├── omnispeak.pin            pinned upstream commit
└── (generated, not committed) omnispeak/ .build_sdl2/ libs/ sdl2-ios6/ packages/ .theos/
```

## Credits and licence

- **Maintainer:** Farid Irwan
- [Omnispeak](https://github.com/sulix/omnispeak) by David Gow (sulix) and
  contributors, licensed under the GNU GPL v2. It includes the DOSBox OPL
  emulator and Nuked OPL3.
- [SDL 2.0.3](https://www.libsdl.org), zlib licence.
- Commander Keen is a trademark of id Software. This project is not affiliated
  with or endorsed by id Software, Apogee or the Omnispeak authors, and it does
  not include any game data.

The app links Omnispeak, so the built application must be distributed under the
GPL. The code in this repository is licensed under the GNU General Public
License, version 2, the same licence as Omnispeak. See [LICENSE](LICENSE).
