# Animated Face · macOS Screen Saver

The same single-file face, running as a macOS screen saver. The `.saver` bundle is a
`ScreenSaverView` hosting a `WKWebView` that loads `index.html` from its own Resources
folder — so the screen saver and the web page are always the same code.

## Build

```bash
./build.sh                                   # → AnimatedFace.saver
cp -R AnimatedFace.saver ~/Library/Screen\ Savers/
```

Requires Xcode command line tools. The script targets `arm64`; on an Intel Mac change
`ARCHS` in `build.sh` to `x86_64-apple-macos13.0` (or pass both to make it universal).

Then: **System Settings → Screen Saver → Other → Animated Face**.

To uninstall: `rm -rf ~/Library/Screen\ Savers/AnimatedFace.saver`

## Screen-saver mode

The bundle injects `window.__SAVER__ = true` before the page loads. In that mode the page:

- hides the panel, the ☰ handle, the hint line and the cursor
- starts **Natural** playback automatically
- multiplies every idle gap by **4.5×** — roughly 11–30 seconds of quiet between
  expressions, and 30–60 seconds for the occasional long stare. A screen saver that
  pulls a face every four seconds gets annoying fast.
- disables cursor following (there is no cursor)

The preview thumbnail in System Settings uses a smaller multiplier (1.6×), otherwise
you would almost never catch it doing anything in that little rectangle.

You can get the same thing in a browser: <https://irrwood.github.io/animated-face/?saver=1>
— and tune the pacing with `&idle=8`.

## Notes

- The bundle is ad-hoc signed (`codesign -s -`). Recent macOS refuses to load unsigned
  screen savers; ad-hoc signing is enough for a locally built one. If macOS still
  refuses after an OS upgrade, rebuild.
- Animation is driven by the page's own `requestAnimationFrame`, not by
  `animateOneFrame()`, so the saver runs at the display's refresh rate.
