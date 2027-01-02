# Holo for iPhone

Holo is a call app in which each person appears to the other as a live 3D figure instead of a video
feed. This is the native iPhone app. It joins the same calls as the
[Holo web app](https://github.com/YCienne/Holo) and stands the other person, life-size, in your room.

Camera video never leaves the phone: only movement data and voice are sent, and neither is stored.

## Status

Early development. The app can start a call and share its link, or join one by its room code. It plays
the other person's voice, and stands them in your room as a life-size figure that moves with them:
made of points, or a realistic person if you [add one](#the-realistic-character-optional). It sends your voice, and the movement of your
head and face. To send your whole body, stand the iPhone upright, tap the standing person and step
back: the other person then appears on a plain background, because the iPhone can't show your room
and follow your body at the same time. Phases, gates and tasks are in
[`ROADMAP.md`](ROADMAP.md).

To connect a call, the app sends the signalling server a random ID made for that call. It also sends
your phone's network addresses, which the server passes on to the other person. During the call, it
tells the other person's device whether your hologram is on, how much movement your network allows,
and when you hang up.

If a call drops, the app tries to get it back for 30 seconds. On a weak network it sends less
movement, and then none, to keep the voices clear. When you lock the iPhone or switch to another app,
your hologram turns off and the voices carry on.

## What you need

- Linux, or Windows with WSL (developed on Ubuntu 24.04 in WSL)
- Swift 6.4
- [xtool](https://github.com/xtool-org/xtool), set up with an Apple ID and the iOS SDK from
  Xcode 27.3
- An iPhone on iOS 18 or later, with Developer Mode on. The test phone is an iPhone 12.

## Test

The logic in `HoloCore` is tested on Linux, without a phone:

```bash
(cd HoloCore && swift test)
```

GitHub runs these tests on every pull request and builds the app on a Mac, without signing it
([`checks.yml`](.github/workflows/checks.yml)).

## Build and install

Run these from the repository root:

```bash
export APPIMAGE_EXTRACT_AND_RUN=1   # lets xtool's AppImage run without FUSE
xtool dev build                     # build only
xtool dev                           # build and install on the connected iPhone
xtool dev run -c release            # the same, but optimised: use it for real calls and measuring
```

The first build downloads the WebRTC library, about 46 MB.

In WSL, connect the iPhone first, from PowerShell. `usbipd list` shows its bus ID:

```powershell
usbipd attach --wsl --busid <busid>
```

Apps signed with a free Apple ID stop opening after 7 days. Run `xtool dev` again to renew them.

## The realistic character (optional)

The app can show a realistic person made from a selfie. That file is never in this repository, so
without one the app shows the points figure. To add your own:

1. Make a character at [Avaturn](https://avaturn.me), with the type **T2**: T1 faces can't move.
   Export it as GLB, and keep it outside this repository.
2. Check it: `python3 scripts/check-character.py "path/to/character.glb"`
3. Convert it with [Blender](https://www.blender.org) 4.5, which writes a USDZ that Git ignores:

   ```bash
   blender --background --factory-startup --python-exit-code 1 \
     --python scripts/convert-character.py -- "path/to/character.glb"
   ```

Build again, open **Figure** on the first screen, and choose **Character**. It moves with made-up
movement, or shows each of its face shapes by name, so you can check it without a call.

An app you build with a character inside contains that person's likeness, so don't share that build.

## Layout

- `Sources/Holo/`: the app, which holds everything that needs the phone
- `scripts/`: checks and converts the realistic character
- `HoloCore/`: plain logic with no Apple frameworks, in its own Swift package
