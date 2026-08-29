# Animated Face

**English** · [简体中文](README.zh-CN.md)

A single-file animated face playground. No dependencies, no build step — open `index.html` and it runs.

**▶ [Live demo](https://irrwood.github.io/animated-face/)**

![deps](https://img.shields.io/badge/deps-0-brightgreen) ![size](https://img.shields.io/badge/single%20file-~64KB-blue) ![license](https://img.shields.io/badge/license-MIT-black)

---

## What it is

A face — white eyes on black — that blinks, glances around, yawns, drools, and then licks the drool away. Every expression is geometry drawn live on a canvas: **no images, no keyframes**.

It started as a 12.5-second GIF and a 20.4-second MP4. Both were taken apart frame by frame to measure the geometry and the timing, then rebuilt in code — so you can recolour it, restyle it, retime it, and extend it with expressions the original never had.

## Run it

Open the [live demo](https://irrwood.github.io/animated-face/), or:

```bash
git clone https://github.com/irrwood/animated-face.git
open animated-face/index.html      # macOS, or drag the file into any browser
```

It starts full-screen, playing every expression in turn, with the panel collapsed. Press `H` or hit ☰ in the corner to open the panel.

## 16 expressions

| | | | |
|---|---|---|---|
| Idle | Squint wink | Happy squint | Yawn |
| Drool | Lick | Smile | Peek |
| Surprised | Sad | Angry | Sleepy |
| Doubtful | Wink | Heart | Dizzy |

The first seven come from the original animation; the rest are additions.

## Three playback modes

- **Nostalgia** — replays the original timeline, a 12.5-second loop, with every segment length taken from the frame-by-frame measurements
- **Play all in order** — walks through all 16
- **Natural** — weighted-random picks with random durations, separated by 2.4–6.5 second idle gaps (occasionally 7–13 seconds). Roughly 70% of the time is idle, which is what makes it read as alive

There is also a **dot dial**: a 4×4 grid where each dot is an expression. Drag the white puck to pick one — **the current expression finishes before the new one starts**, so nothing is ever cut off mid-animation.

## How the animation is built

Every expression has an **enter / hold / exit** phase, and every *part* — eyes, mouth line, drool, tongue, open mouth — has its own delay, duration and easing curve. Switching expressions retracts the current one before the new one enters, so the transition is a visible deformation rather than a cut.

Three transition styles: retract-and-enter (default), direct morph, and fade (the original's trick: 2 frames out, 2 blank, 3 frames in).

### Measurements taken from the source animation

Every dimension is expressed relative to the **eye diameter**, so it is resolution-independent.

| | Measured |
|---|---|
| Eye diameter | 46px @400×300 → `0.153 × min(w,h)` |
| Eye spacing / eye diameter | 3.50 |
| Yawn outer diameter | 0.345 × min(w,h) |
| Yawn ring thickness | **constant** at 6.9% of the fully-open diameter — it does *not* scale with how far the mouth is open, so the mouth starts as a solid dot |
| Yawn open / hold / close | 0.30s / 0.70s / 0.27s |
| Inner tongue | ellipse at `(0, +0.46R)`, semi-axes `0.72R × 0.40R`, clipped to the inner circle |
| Upper fangs | x centres at −0.52 / −0.19 / +0.23 / +0.57 R — the irregular spacing of the hand-drawn original |
| Smile arc width / sag ratio | 0.98 eye-diameters / 0.081 |
| Mouth stroke width | 0.098 eye-diameters, rising to **0.346** while drooling (3.5×) |
| Drool length | 2.19 eye-diameters, grown over 1.85s |
| Tongue lick | rotates about a fixed pivot above the mouth line, −42° → +66°, in 0.45s |
| Ring / inner tongue / stuck-out tongue | `#EB4100` / `#EF7D71` / `#EC301A` |

### Implementation notes

- **Eye shapes interpolate.** Circle, heart and cross are each written as a polar radius function (angle → radius) and lerped point by point, so the heart *grows its point* out of the circle and the dizzy cross *splits open* — neither is a crossfade between two sprites.
- **Eyelids erase** with `destination-out`. A blink is the upper lid coming down, leaving the bottom crescent — the same way a real eye closes.
- **The tongue is a thick stroked line** whose midpoint and tip each chase their target through a damped spring, so it lags when it swings and rebounds when it stops. The spring stiffens on retraction so it snaps back into the mouth, and a leash keeps it from flying off under extreme settings.
- **The tongue is clipped** to the mouth curve, so it appears to come out of the mouth rather than sit on top of the face.
- A layer of idle behaviour always runs underneath: random saccades, blinks (22% chance of a double blink), floating, breathing, jitter and the occasional hop.

## What the panel exposes

Eyes (size, aspect, roundness, spacing, vertical position, glow), mouth (size, position, stroke width), 8 colours, body (a wobbling jelly blob), motion (blink rate and speed, gaze rate and range, float, breathe, jitter, head tilt, morph speed, cursor following, hop), and transition timings.

Four presets: Default / Minimal / Robot / Jelly.

Settings live in the URL hash and in localStorage, so "Copy link" hands someone else your exact configuration.

## Export

PNG still, 13-second WebM recording, config JSON, or a link with the settings baked in.

## Keyboard

| Key | |
|---|---|
| `1`–`9` `0` `q` `w` `e` `a` `t` `p` | switch expression |
| `R` | play the nostalgia sequence |
| `Space` | pause |
| `H` | show / hide the panel |
| `B` | blink now |
| click the face | poke it |

There is an easter egg. Go find it.

## Bilingual UI

`EN` / `中` in the title bar switches the whole interface. The choice is remembered in localStorage.

## macOS screen saver

The same face, as a screen saver — a `.saver` bundle wrapping the page in a `WKWebView`:

```bash
cd screensaver && ./build.sh && ./install.sh
```

Then **System Settings → Screen Saver → Other → Animated Face**. Idle gaps are stretched
4.5× in screen-saver mode (≈11–30s of quiet between expressions), because a face that
pulls a new expression every four seconds gets annoying on a wall.

If a display ever gets stuck showing the screen saver, press a key — real input is the
only thing that clears it. That is Apple's screen-saver lifecycle bug; what is known
about it, and the three detection approaches that were measured and failed, are written
up in [screensaver/README.md](screensaver/README.md).

## License

MIT
