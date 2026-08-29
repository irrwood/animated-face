# Animated Face · macOS Screen Saver

The same single-file face, running as a macOS screen saver. The `.saver` bundle is a
`ScreenSaverView` hosting a `WKWebView` that loads `index.html` from its own Resources
folder — so the screen saver and the web page are always the same code.

Verified working on macOS 26.6.1 (Tahoe), Apple silicon, on both a built-in and an
external display.

## Build and install

```bash
./build.sh && ./install.sh
```

Then: **System Settings → Wallpaper → Screen Saver → Other → Animated Face**.

To uninstall: `rm -rf ~/Library/Screen\ Savers/AnimatedFace.saver`

Requires the Xcode command line tools. `build.sh` produces a universal binary, so the
same bundle works whether the host process runs arm64 or x86_64.

## Why the first version showed a frozen frame

Three separate things, all of which had to be fixed:

**1. WebKit suspended the page.** This is the big one. Inside `legacyScreenSaver` —
the sandboxed app extension that hosts every third-party `.saver` since Sonoma — the
window hierarchy is reported to WebKit as *occluded*. WebKit responds the way it does
for a background tab: `document.hidden` becomes `true`, `requestAnimationFrame` stops
firing, `setInterval` is throttled to roughly 1 Hz, and since macOS 26.4 the rendered
content simply disappears a few seconds in. The fix is a private WKWebView SPI,
`-[WKWebView _setWindowOcclusionDetectionEnabled:]`, called with `NO`
(see `disableWindowOcclusionDetection` in [src/AnimatedFaceView.swift](src/AnimatedFaceView.swift)).
This is the same workaround `liquidx/webviewscreensaver` landed for the Sonoma
regression. As a second layer, a document-start user script pins `visibilityState`
to `visible` and swallows `visibilitychange`, so nothing in the page pauses itself.

**2. The binary was the wrong Mach-O type.** `swiftc -emit-library` alone emits an
`MH_DYLIB`. A loadable plug-in bundle has to be `MH_BUNDLE`, which needs
`-Xlinker -bundle`. Check with `otool -hv` — the filetype column must say `BUNDLE`.

**3. The web view was sized against the wrong screen.** The host hands each display its
own `ScreenSaverView`, and at `init` time there is no window yet. Guarding against
"bounds arrived in backing pixels" by comparing to `NSScreen.main` made the external
display's honest 2304×1296 look like a 2× value, and its web view got clamped to the
built-in display's 1512×982. The comparison now uses the widest of *all* screens.

Two further Tahoe quirks are worked around rather than fixed: `stopAnimation` is not
called on a normal screen-saver exit, and `ScreenSaverView` instances accumulate
instead of being released — so teardown runs from `deinit` as well.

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

## Debugging

There is no console and no debugger inside the screen-saver host, so the view logs a
handful of lines per start to the unified log:

```bash
log stream --predicate 'subsystem == "io.github.irrwood.animated-face"' --style compact
```

You get one `init` / `webview created` / `loading` trio per display, a `已加载` line
carrying the page's own report (`ready`, CSS size, canvas size, `visibilityState`), and
a line when the frame pump changes gear. `rAF 正常，心跳降到 2Hz` means the page is
animating itself; `rAF 停摆，改由原生 30Hz 驱动` means WebKit suspended it anyway and
the native fallback took over.

To watch it without waiting for the idle timer:

```bash
open -a /System/Library/CoreServices/ScreenSaverEngine.app
```

## Known issue: a stuck host process

**If a display gets stuck showing the screen saver and stops responding, press a key or
move the mouse.** Real hardware input is the only thing that clears it — `pkill`,
restarting `WallpaperAgent`, and `caffeinate -u` all fail, and killing the host just
makes `WallpaperAgent` relaunch it and cover the screen again.

This is Apple's screen-saver lifecycle bug (FB19204084 / FB19201567), not something this
bundle causes, but this bundle makes it expensive. When `legacyScreenSaver` outlives
`ScreenSaverEngine`, its full-screen window stays up and keeps rendering. Because we
turn off occlusion detection, WebKit never suspends, and the leftover instance costs
roughly half a core doing nothing visible:

| process | CPU |
|---|---|
| `com.apple.WebKit.GPU` | ~30% |
| `com.apple.WebKit.WebContent` ×2 | ~10% |
| `legacyScreenSaver` | ~6% |

There is no way to detect this from inside the view. Three approaches were measured and
all three fail:

- **Window state.** Identical while displayed and while orphaned — same `isVisible`,
  same `occlusionState` (`8192`, i.e. `.visible`), same `isOnActiveSpace`, `alphaValue`,
  `visibleRect`, `superview`, `isHiddenOrHasHiddenAncestor`. Nothing distinguishes them.
- **Looking for the host process.** `sysctl(KERN_PROC_ALL)` runs inside the sandbox but
  cannot see `ScreenSaverEngine` at all — it reports "not running" even while the engine
  is alive. Acting on that would blank a live screen saver, which is worse than the leak.
- **The system notification.** `com.apple.screensaver.didstop` is never posted on macOS
  26.6 — neither is `didstart`. An observer is wired up anyway (it costs nothing and is
  correct if Apple ever posts it), but nothing currently triggers it.

If someone finds a signal that actually distinguishes the two states, that is the missing
piece — please open an issue.

## Notes

- **The native fallback.** If WebKit ever suspends the page despite the SPI (Apple keeps
  breaking this differently each release), a native timer calls `window.__kick()`, which
  drives one frame whenever `requestAnimationFrame` has been quiet for 40 ms. While
  `rAF` is healthy that probe runs at 2 Hz and does nothing; if it stalls, the pump
  switches to 30 Hz and drives the animation itself. So the worst case is 30 fps rather
  than a still image.
- **Private API.** `_setWindowOcclusionDetectionEnabled:` is SPI. It is guarded by
  `responds(to:)`, so a future macOS that removes it degrades to the native pump instead
  of crashing. It also means this bundle is fine ad-hoc signed for personal use but
  would not pass App Store review.
- The bundle is ad-hoc signed (`codesign -s -`). Recent macOS refuses to load unsigned
  screen savers. If macOS starts refusing it after an OS upgrade, rebuild.
- `install.sh` kills the running host before copying — dyld will not re-read a bundle
  image it has already loaded under the same path, so a plain `cp` over a live install
  leaves the old code running.
