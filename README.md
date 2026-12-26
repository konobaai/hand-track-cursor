# Hand Track Cursor

Control your Mac with hand gestures, so you can keep eating. Uses only Apple frameworks. Video and speech stay on your Mac.

| Gesture | What it does |
|---|---|
| Full hand, palm to camera | Start or stop control |
| Point (index finger) | Move the cursor inside the four corners you set |
| Quick pinch | Click; pinch twice to double-click |
| Hold a pinch and move | Drag the page to scroll |
| Three fingers, raise or lower | Scroll |
| Cheese (index and middle) | Start or stop dictation |

## Run

Needs macOS 26 or later and Xcode.

```bash
./build.sh && open "build/Hand Track Cursor.app"
```

Allow the camera, then follow the calibration steps. Calibrate again if you move your seat or your Mac. Starting control asks for Accessibility, and dictation asks for the microphone. Change speeds and sensitivity any time from the menu bar icon > Calibrate and tune.
