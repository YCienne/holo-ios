# Holo for iPhone: roadmap

This file holds every phase, its gate and its tasks. Keep the format below, so progress stays easy to read:

- A phase starts with a line `## Phase <number>: <name>`.
- `Gate:` is the condition I approve before the next phase starts.
- `Approved:` is `no` until I approve the gate, then `yes`.
- `Paused: yes` means the phase waits, and its text is kept for later. Skip it when looking for the next task.
- `Check:` is the command to run after every task in that phase.
- Tasks are lines `- [ ] <number>. <task>`. Done tasks are `- [x]`.
- A task ending in `(review)` needs me to try it on my iPhone before it's ticked, even when its check passes.

## Phase 1: Join a call
Gate: My iPhone joins a call started in the web app, and I hear the person on the PC
Approved: yes
Check: `(cd HoloCore && swift test) && APPIMAGE_EXTRACT_AND_RUN=1 xtool dev build`

- [x] 1. Set up the repository: the app with xtool, named Holo on the home screen, the `HoloCore` package with one passing test, a `.gitignore` and a `README.md` saying how to build and install.
- [x] 2. Add the WebRTC library, create a peer connection when the app opens, and show on screen that it worked. This proves the library builds, installs and runs through xtool. If it doesn't, stop and tell me before trying another library. (review)
- [x] 3. `HoloCore`: every signalling and control message in the Holo protocol, with validation and tests, carried over from the web app.
- [x] 4. `Connection`: join a room by its code over WebSocket, with a clear message for a wrong code, a full room and a server that is still waking up.
- [x] 5. GitHub Actions: run the `HoloCore` tests on every pull request, and build the app on a macOS runner.
- [x] 6. Claude code review on pull requests, with the web app's workflow files, made stricter about which commands Claude can run. Claude can comment, but can't edit or push.
- [x] 7. `Connection`: fetch the ICE settings, answer the web app's offer, exchange ICE candidates, and play the other person's voice. (review)
- [x] 8. `Connection`: receive both data channels. Send `hologram: off` when `control` opens, because this app doesn't send movement yet, and `bye` when I hang up. Show how many movement messages arrive each second. (review)

## Phase 2: See them in my room
Gate: The person on the PC stands life-size on my floor and moves with them
Approved: yes
Check: `(cd HoloCore && swift test) && APPIMAGE_EXTRACT_AND_RUN=1 xtool dev build`

- [x] 1. `HoloCore`: unpack and validate `pose` messages, and drop late ones, with tests.
- [x] 2. `HoloCore`: play frames slightly behind live and blend between them, carrying over the web app's logic, numbers and tests.
- [x] 3. `Figure`: draw a points figure from one saved frame: dots for the joints and lines for the limbs, behind a `Renderer` protocol. (review)
- [x] 4. `Figure`: add a simple head that turns with `head`, with eyes and a mouth that move with the `face` scores. (review)
- [x] 5. `Room`: find the floor, let me place the figure by tapping, and never stand it on a table. Add a soft shadow under the figure. (review)
- [x] 6. Drive the figure from a live call, at real size. Keep only the frames that playback needs, so waiting ones can't fill the memory. When the other person's legs aren't visible, show them from the waist up at their real height, fading out below. (review)
- [x] 7. Hologram paused, weak connection and no new frames: show the right label and a gentle idle movement instead of freezing. (review)
- [x] 8. Replaced by task 5 of the Showcase phase, which measures an optimised build. It was: measure frame rate, delay, heat and battery use over a 10-minute call.

## Phase 6: Showcase
This phase comes next, before phases 3, 4 and 5. I'm still receiving only. Afterwards the project pauses.

Gate: I've filmed a realistic person standing in my room, moving and talking live
Approved: no
Check: `(cd HoloCore && swift test) && APPIMAGE_EXTRACT_AND_RUN=1 xtool dev build`

The selfie, the GLB and the USDZ are never committed, because this repository is public. Without them the app still builds, and shows the points figure.

- [x] 1. Prove the path. I make my character from a selfie at Avaturn and give you the GLB file. Check its skeleton, its ARKit face shapes, its size and its textures. Convert it to USDZ with a script that runs Blender in the background, load it through xtool on my iPhone, lift an arm and blink. If the face shapes are missing, stop and tell me. (review)
- [x] 2. `HoloCore`: joint positions to bone rotations, carrying over the logic and tests of the web app's `avatar/retarget.ts`.
- [ ] 3. The 52 face scores and the head rotation drive its face and head. (review)
- [ ] 4. A `RealisticRenderer` behind the `Renderer` protocol, in the room on a live call at real size. Keep the points figure as a backup. Legs that aren't visible stand still. (review)
- [ ] 5. An optimised build. Measure frame rate and heat over three minutes, and reduce the character's detail if needed. (review)
- [ ] 6. Film the demo and take screenshots for my blog. (review)

## Phase 3: Let them see me
Gate: Both people hear each other, and my face moves on the other side
Approved: no
Paused: yes
Check: `(cd HoloCore && swift test) && APPIMAGE_EXTRACT_AND_RUN=1 xtool dev build`

- [ ] 1. Send my voice, with a mute button and a clear message if microphone access is refused. (review)
- [ ] 2. `Tracking`: read my face and head from the front camera while the back camera shows the room.
- [ ] 3. `Tracking`: turn ARKit's face and head data into the Holo protocol's names and axes, with tests.
- [ ] 4. Send `pose` messages about 30 times a second, rounded as the protocol says. (review)
- [ ] 5. Hologram off and on: stop tracking and sending at the source, with a test that no `pose` messages are sent while it's off.
- [ ] 6. Measure frame rate, delay, heat and battery use again, now with tracking on. (review)

## Phase 4: My whole body
Gate: The other person sees my body move as well as my face
Approved: no
Paused: yes
Check: `(cd HoloCore && swift test) && APPIMAGE_EXTRACT_AND_RUN=1 xtool dev build`

- [ ] 1. Test the options for front-camera body tracking on my iPhone 12 (Vision and MediaPipe), record the results in `docs/measurements.md`, and agree one with me.
- [ ] 2. Agree with me how a call switches between seeing the other person in my room and tracking my body.
- [ ] 3. `Tracking`: send my upper body, then my legs when they are visible. (review)
- [ ] 4. Distance modes: detailed face and upper body when I'm close, full body when I'm far, switching at about 1 metre without flicker. (review)
- [ ] 5. When I'm far, keep the best close-up face and move it with my head, my voice and automatic blinks. (review)

## Phase 5: Ready for real calls
Gate: A call survives a bad network, and I'd show it to someone
Approved: no
Paused: yes
Check: `(cd HoloCore && swift test) && APPIMAGE_EXTRACT_AND_RUN=1 xtool dev build`

- [ ] 1. Reconnect a dropped call for about 30 seconds, from either side. Don't send the new connection candidates that belong to the old one. Act on the end of the other side's candidates, with a time limit on connecting, because WebRTC 159 has no signal for it and can wait forever.
- [ ] 2. The weak network steps: Normal, Reduced and Frozen, matching the web app.
- [ ] 3. Start a call from the iPhone and share its link.
- [ ] 4. Compare the points figure with a VRM avatar on the iPhone and choose one. (review)
- [ ] 5. Handle a phone call, a locked screen and leaving the app during a call. (review)
