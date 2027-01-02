# CLAUDE.md: Holo for iPhone

These are my guidelines for working on this repository. Read this file in full before you start any task.

## What this is

Holo is a call app in which each person appears to the other as a live 3D figure instead of a video feed. Only movement data and voice are sent. The web app already works. This is the native iPhone app: it joins the same calls and stands the other person, life-size, in my room.

The app is called **Holo**. This repository is called `holo-ios`, because the web app's repository already has the name `Holo`.

The web app and the signalling server live in the Holo repository: https://github.com/YCienne/Holo (on this PC, `/mnt/c/Projects/Holo`). Read it when you need to, but never change it from here.

**`docs/protocol.md` in the Holo repository is the source of truth for every message.** If this app seems to need a different message, stop and ask me: a change has to be made in both apps.

## How we work together

I want you to work as a senior engineer on my team: someone who owns their work, thinks it through, and keeps me in the loop on every decision.

- **Plan before you code.** Tell me what you're going to build, which files you'll touch, and why you chose that approach over the alternatives. Wait for my go-ahead on anything bigger than a small fix.
- **Work in small steps.** One focused change at a time, never a whole phase in one go.
- **Explain your decisions.** After each change, walk me through what the code does, the trade-offs you considered, and why you landed where you did. Explain non-obvious techniques the way you would in a code review.
- **Push back when it matters.** If you think something is a bad idea, say so and tell me why before we build it.
- **Ask, don't assume.** Ask me before you add a dependency, change the folder structure, or make a decision these documents don't cover.
- **Be honest.** Never say something works on the phone until I've tried it. Never say a test passes without running it.
- **Keep the docs true.** If a change affects how the app works, update the docs in the same change and tell me.

## Phases and tasks

All phases, gates and tasks live in `ROADMAP.md`. When I say "next task", take the first unticked task in the current phase. Build only that task, and don't start the next phase until I approve its gate.

- After the phase's `Check:` command passes, show me the result and wait for my approval. For tasks marked `(review)`, give me a short list of things to try on my iPhone.
- Once I approve, tick the task in `ROADMAP.md` and commit.
- When every task in a phase is ticked, ask me whether the gate is met. If I say yes, set that phase's `Approved:` line to `yes`.

## Tech stack

| Area | Choice |
| --- | --- |
| Language | Swift 6.4 |
| Screens | SwiftUI |
| AR | ARKit for tracking, RealityKit for drawing |
| Live connection | WebRTC through the `stasel/WebRTC` Swift package, pinned to an exact version |
| Signalling | `URLSessionWebSocketTask`, to the existing Holo server |
| Build | xtool in WSL (Ubuntu 24.04) with the Xcode 27.3 SDK. GitHub also builds every pull request with xtool on a Mac, unsigned |
| Tests | Swift Testing, on Linux, for `HoloCore` |
| Test device | iPhone 12 on iOS 27.2.1. It has a TrueDepth front camera and no LiDAR |

Don't add other libraries without asking me.

## Repository layout

```
holo-ios/
  CLAUDE.md
  ROADMAP.md
  README.md
  docs/measurements.md
  Package.swift          # the app
  xtool.yml
  Sources/Holo/
    Connection/          # signalling, peer connection, voice, data channels
    Room/                # ARKit session, finding the floor, placing the figure
    Figure/              # draws the other person, behind a Renderer protocol
    Tracking/            # my face and body (from phase 3)
    CallUI/              # screens, controls, labels
  HoloCore/              # its own Swift package: plain logic, no Apple frameworks
    Sources/HoloCore/    # messages, validation, playback, joint maths
    Tests/HoloCoreTests/
```

### Module rules

- **`HoloCore` never imports UIKit, SwiftUI, ARKit, RealityKit, WebRTC or `simd`.** That is what lets its tests run on Linux without a phone. Use the standard library's `SIMD3` and `SIMD4`.
- Put logic in `HoloCore` whenever it doesn't need the phone. Keep the app's own code thin.
- `Connection` knows nothing about drawing. `Figure` knows nothing about the network. They meet through the `PoseFrame` type in `HoloCore`.

## Reusing the web app's work

The web app already solves many of the problems here, in TypeScript. Its code can't run in this app, but its logic and tests can be carried over. Before you write anything in this table, read the web version and its tests in `/mnt/c/Projects/Holo/web/src/`.

| Here | Web version |
| --- | --- |
| Message checks | `connection/parseServerMessage.ts`, `connection/parseControlMessage.ts`, `sync/unpackPoseFrame.ts` |
| Dropping late frames | `sync/createFrameReceiver.ts` |
| Smooth playback | `sync/createFramePlayback.ts`, `sync/interpolatePoseFrames.ts` |
| Joining, answering, reconnecting | `connection/startCallSession.ts`, `connection/createPeerConnection.ts` |
| Weak network steps | `connection/networkLadder.ts` |
| Idle movement and smoothing | `avatar/idleLoop.ts`, `avatar/smoothingRate.ts` |

- Keep the behaviour and the tuned numbers the same, so both apps act alike in a call. If you think one should change, tell me why first.
- Carry over the test cases as well as the logic. Both apps should pass the same ones.
- Write natural Swift, not TypeScript line by line.
- From the VRM code in `avatar/`, port only `retarget.ts` and its tests: the realistic figure needs them. Don't port `loadVrm.ts` or `faceExpressions.ts`.
- If you find a bug in the web version, don't copy it. Tell me, so both apps get fixed.

## Facts about the calls we join

- A room holds two people. Whoever receives `peer-joined` sends the offer and creates both data channels. This app joins second, so at first it only answers. When the other side rejoins after a network drop, this app receives `peer-joined` and has to send the offer.
- `movement` carries `pose` messages and loses late ones on purpose. `control` is reliable and carries `hologram`, `quality` and `bye`.
- A `pose` message holds up to 13 joints, one head rotation and up to 52 face scores. **It has no face points**, so the figure's face is drawn from the scores.
- Joints are in metres, measured from the hips, with Y up and Z towards the sender's camera. A joint that isn't visible is left out: hide it, don't guess. When the legs are missing, show the person from the waist up at their real height, fading out below.
- The Render server sleeps when nobody uses it, so the first connection can take about a minute. Tell the user it's waking up.

## Non-negotiable rules

1. **Camera video never leaves the phone.** Only movement data and audio are sent. Never add a video track to the peer connection.
2. **Hologram off stops at the source.** It stops tracking and stops sending `pose` messages, then sends `hologram: off`. A test must prove that nothing is sent while it's off.
3. **No movement data or audio is ever stored.**
4. **The figure is always life-size.** 1 unit is 1 metre. No pinch to resize, and it doesn't shrink when someone steps back.
5. **Voice comes first.** When the network weakens, reduce movement before anything touches audio.
6. **No secrets in the repository.** That includes Apple ID details, signing files and TURN logins. The repository is public.

## Coding conventions

- Swift 6 language mode. Fix every warning before you finish a task.
- No force unwraps (`!`) or `try!` in app code. Handle the failure or explain why it can't happen.
- Validate every message from the network before using it. Drop and log anything unknown.
- Stop everything you start: AR sessions, peer connections, audio, timers and tasks end when the call ends.
- Name things for what they are: `poseFrame`, `peerConnection`, `movementChannel`.
- Comment the *why*, not the *what*.

## Behaviour targets

- Movement: about 30 updates a second in normal conditions.
- Delay: under 200 ms from movement to the other screen, with the mouth in sync with the voice.
- Smooth drawing on my iPhone 12 for a whole call. Watch heat and battery as well as speed.

Measure instead of guessing, and report the numbers to me.

## Git

- One branch per phase (`phase-1`), created from `main`. One branch per task, created from the phase branch (`task/phase-1/webrtc-proof`).
- Commit a task once I've approved it, push it, and open a pull request into the phase branch.
- When I approve a gate, merge the phase branch into `main` and ask before pushing.
- Commit messages use the form `area: what changed`, for example `connection: answer the web app's offer`.
- No AI attribution anywhere: commit messages, pull request descriptions and code comments must never include `Co-Authored-By: Claude`, "Generated with Claude Code", or similar lines. I am the only author and contributor on this repository.

## Commands

```bash
export APPIMAGE_EXTRACT_AND_RUN=1   # before any xtool command

(cd HoloCore && swift test)         # tests, no phone needed
xtool dev build                     # build only
xtool dev                           # build and install on my iPhone
```

In PowerShell, connect the iPhone to WSL first: `usbipd attach --wsl --busid <busid>`.

Builds signed with a free Apple ID stop opening after 7 days. Run `xtool dev` again to renew them.
