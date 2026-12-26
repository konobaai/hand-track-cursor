<p align="center">
  <img src="Resources/logo.png" width="128" alt="Hand Track Cursor logo: a thumb and finger closing on a dot">
</p>

<h1 align="center">Hand Track Cursor</h1>

<p align="center">Control your Mac with hand gestures, so you can keep eating.</p>

Hand Track Cursor watches your hand through the Mac's camera and turns gestures into cursor movement, clicks, scrolling and typing. It lives in the menu bar and uses only Apple frameworks, with no third-party code.

## Gestures

| Gesture | What it does |
|---|---|
| **Full hand**, palm to the camera | Start or stop control |
| **Point** with your index finger | Move the cursor |
| **Quick pinch** | Click. Pinch twice quickly to double-click |
| **Hold a pinch** and move | Drag the page to scroll, without clicking |
| **Three fingers**, then raise or lower your hand | Scroll. Further from where you started is faster |
| **Cheese** (index and middle fingers) | Start or stop dictation |

Until you show a full hand, the other gestures do nothing to your Mac. Show it again before you pick up food, because holding a fork can look like a pinch.

## Install

You need macOS 26 or later, a camera, and Xcode 26 or later to build the app.

```bash
git clone https://github.com/konobaai/hand-track-cursor.git
cd hand-track-cursor
./build.sh
open "build/Hand Track Cursor.app"
```

macOS asks for each permission when it is first needed:

| Permission | Why |
|---|---|
| Camera | To see your hand |
| Accessibility | To move the cursor, click, scroll and type |
| Microphone | To dictate. Only used while dictation is on |

## Calibrate

The app opens on calibration the first time. Sit where you normally eat, then:

1. Show your full hand, palm to the camera.
2. Pinch and hold.
3. Point to four corners, holding still at each: **upper right, upper left, lower left, lower right**.

The four corners become the edges of your screen. Your index knuckle steers the cursor, not your fingertip, so move your whole hand. Calibrate again if you move your seat or your Mac.

## Tune

Choose **Calibrate and tune…** from the menu bar icon, then open **Tune**. Changes apply straight away and are saved. A practice pad lets you try them without touching the rest of your Mac while control is off.

| If this happens | Change this |
|---|---|
| The cursor is too slow or too fast | **Pointing area**: smaller is faster |
| The cursor shakes | Raise **Steadiness** |
| The cursor lags behind your hand | Lower **Steadiness** |
| Pinches are missed | Raise **Pinch closes below** |
| It clicks when you didn't pinch | Lower **Pinch closes below** |
| Clicks turn into scrolling | Raise **Longest click pinch** or **Click movement allowed** |
| Double-clicks are missed | Raise **Double click gap** |
| Control starts or stops by accident | Raise **Full hand hold** |

## Troubleshooting

- **Control won't start.** Turn on Hand Track Cursor in System Settings > Privacy & Security > Accessibility, then start again.
- **Full hand isn't recognized.** Face your palm to the camera with your thumb out, in good light. The **Camera** section in Tune shows which fingers it sees.
- **Dictation takes a while the first time.** macOS may need to download Apple's speech model for your language.
- **Permissions reset after every build.** Add an Apple Development certificate in Xcode. Without one, macOS treats each build as a new app.

## Privacy

Hand tracking and speech recognition run on your Mac. Video and audio are never saved or uploaded. The camera stays on while the app is open, so quit the app to turn it off.

## Limits

- No right-click, drag and drop, or two-handed gestures.
- With several displays, the cursor stays on the one it is already on.
- Dictation uses your Mac's main language.

## Development

```bash
swift test
```

| Path | Contents |
|---|---|
| `Sources/GestureCore` | Gesture recognition, smoothing and calibration. No camera or UI, so it is easy to test |
| `Sources/HandTrackCursor` | The app: camera, cursor control, dictation and windows |
| `Sources/HandTrackCursor/DesignKit.swift` | Colors, fonts and spacing used across the app |
| `Resources` | App icon and menu bar icons |
| `Tests` | Tests using simulated hand positions |

Built with Vision (hand tracking), AVFoundation (camera), Speech (dictation), Core Graphics (cursor and typing) and SwiftUI.

## License

[MIT](LICENSE)
