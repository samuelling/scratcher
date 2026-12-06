# LiveSkratch: working rules

## Keep the web app and the iPhone/iPad app aligned

Sam wants the two apps to stay as close to feature-for-feature as possible. Whenever you add or change a feature, a default, a setting, help text or the WOW switching behaviour in one of them, make the same change in the other in the same piece of work, or say plainly what couldn't be carried over and why.

- Web app: `src/app.html`, `src/dsp.js`, `src/worklet.js`. Run `python3 build.py` to regenerate `index.html`.
- iOS app and AUv3: `ios/Core` (DSP, shared with the Linux tests), `ios/Shared` (UI, settings, help), `ios/App` (RemoteIO host, WOW drive), `ios/AUv3`.
- The DSP lives twice: `src/dsp.js` and `ios/Core/DSP.swift`. Change both.
- Help text and the first-time walkthrough live twice: `HELP` and `WALK` in `src/app.html`, and `ios/Shared/Help.swift`.
- WOW Normal/LiveSkratch switching lives three times: `WOW`/`toLiveSkratch`/`toNormal` in `src/app.html`, `ios/App/WowDrive.swift`, and `wow/scratcher-mode.command`. Normal mode always sets `fader_left = sample` and `fader_right = sample`.
- The built-in test loop is `renderTestLoop` (web) and `TestLoop.synthetic` (iOS).

Never listen in the background: the iOS app stops audio and releases the session when it goes to the background (and has no background-audio mode); the web app stops every input and suspends audio when the page is hidden. Keep it that way in both.

Differences that are platform limits, not gaps:
- In the browser, more than 2 channels of audio in and out only work well in Chrome or Firefox.
- Switching the WOW from the browser needs the File System Access API (Chrome, Edge).
- The AUv3 plugin is iOS only.
- Invisible Hands is web only: the library has JavaScript and Python clients, no Swift one yet.
- Songs from the Music app and videos from Photos (`ios/App/Media.swift`: the picture follows the needle) are iOS app only: a browser can't open either library. On the web, video scratching is Skreen (samuelling/skreen).

## Invisible Hands (web)

`invisible-hands.js` is a copy of the library from samuelling/invisiblehands; refresh it from there when the library changes. LiveSkratch's outputs, controls and cables are in `src/app.html` ("Invisible Hands: the scratch moves other apps"), the same block as Skreen's (samuelling/skreen): a change to one goes into the other. Send to peers on the local lane every frame; throttle everything else to 20 a second.

## Beat to scratch over

Web: `routeBeat`, `pickBeatTab`, `beatUI` in `src/app.html`, the same code as Skreen's: a change to one goes into the other. iOS: `BeatSection` (ios/App/LiveSkratchApp.swift) and the beat in `AppHost.render`; "Play along with other apps" is `.mixWithOthers` on the session.

## Tests

- DSP: `swiftc -O ios/Core/*.swift ios/Tests/main.swift -o /tmp/scratcher-tests && /tmp/scratcher-tests`
- Web: load `index.html` in headless Chrome (Playwright) and check for page errors.

## Commits

End commit messages with the attribution lines given in the session.
