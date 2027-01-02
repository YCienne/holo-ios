# Measurements

Real numbers from real calls, so that nobody has to guess. The test phone is an iPhone 12.

## How to measure a call

1. Install the optimised build with `xtool dev run -c release`. Plain `xtool dev` installs a slower
   build for finding bugs, so its numbers don't count.
2. Unplug the iPhone and let it cool down. Turn off Low Power Mode.
3. Start a call in the web app, join it from the iPhone, and place the figure.
4. Tap **More** (the three dots), then **Measure**. Keep the call going for three minutes, with the other person moving and
   talking. Don't switch figures meanwhile. Stop if the heat reaches critical.
5. Tap **More**, then **Stop measuring**, **before you leave the call**, then **Share the measurements**.
6. Paste the result below, with the date, the network and the PC's browser.

If the realistic character is too heavy, let the phone cool and measure the points figure too. The
difference is what the character costs.

The app shows only the parts of the delay it can time itself, because the two devices' clocks don't
agree. For the whole delay, add the **My tracking** value from the web app's delay readout
(`docs/measurements.md` in the Holo repository says how to show it):

> movement to screen = their tracking + network, one way + playback wait + about one drawn frame (33 ms at 30 a second)

For the other direction, use **My tracking** from this app, and the playback wait from the web app.

The target is under 200 ms.

## Results

None yet with an optimised build.

## Body tracking: Vision or MediaPipe

The app uses Apple's Vision, which is part of iOS. Its 3D body comes in metres, and its 2D body says
how sure it is of each joint, so hidden joints can be left out. MediaPipe is what the web app uses,
but it would be a new library. It hasn't been tried: compare them only if Vision turns out too slow,
too hot or too shaky on the iPhone 12.

Not measured yet.
