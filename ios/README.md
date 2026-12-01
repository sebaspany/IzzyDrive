# IzzyDrive for iOS

SwiftUI app that watches the driver through the front camera and raises escalating alerts when
the model sees drowsiness. Everything runs on the device: no backend, no ARKit, no data leaves
the phone.

Predictions come from the trained `models/IzzyDrive.mlmodel`, run with Core ML + Vision by
`runDrowsinessModel(image:)` in `IzzyDrive/ML/DrowsinessModel.swift`.

## Requirements

- Xcode 15 or later, iOS 15.0+ deployment target, iPhone only (portrait).
  Uploads to App Store Connect / TestFlight need Xcode 26 or later (Apple requirement); the
  TestFlight workflow runs on a `macos-26` runner for this.
- An Apple developer account (a free one works) to run on a device.

## Open and run

1. Open `ios/IzzyDrive.xcodeproj` in Xcode.
2. Select the **IzzyDrive** target → *Signing & Capabilities* → pick your **Team**. Change the bundle
   identifier (`com.sebaspany.IzzyDrive`) if Xcode says it is taken.
3. Choose your iPhone (or a simulator) as the run destination and press **⌘R**.
4. Run the unit tests (alert state machine and face selection) with **⌘U**.

From the command line:

```bash
xcodebuild test -project ios/IzzyDrive.xcodeproj -scheme IzzyDrive \
  -destination 'platform=iOS Simulator,name=iPhone 15'
```

### Simulator vs. physical device

| Feature | Simulator | iPhone |
| --- | --- | --- |
| UI, settings, alert stages, sounds | Yes | Yes |
| Front camera + Vision face detection | No. Blank frames are fed instead, so no face is found and the full frame is used | Yes |
| Speed gate | Use *Features → Location → Freeway Drive*, or turn the speed gate off in Settings | Yes (GPS) |
| “I’m awake” wake word | Unreliable (needs on-device speech recognition) | Yes |
| Background audio / location | Partly | Yes |

On a device, iOS asks for camera and location access when monitoring starts, and for microphone
and speech recognition access when the wake word is enabled. If a permission was denied, enable it
in *Settings → IzzyDrive*.

To walk through all three alert stages while parked, open Settings → *Model (developer)*, set
*Test output* to **Always drowsy** and turn the speed gate off. Set it back to **Off** to use the
trained model.

## Installing on an iPhone without a Mac (TestFlight)

`.github/workflows/testflight.yml` archives the app on a GitHub macOS runner, signs it with
Apple's cloud-managed certificates and uploads it to TestFlight. It needs an Apple Developer Program
membership, but no Mac.

One-time setup:

1. **Bundle ID:** at [developer.apple.com → Identifiers](https://developer.apple.com/account/resources/identifiers/list),
   register an explicit App ID `com.sebaspany.IzzyDrive`. No extra capabilities are needed. To use a
   different ID, set the repository variable `IZZYDRIVE_BUNDLE_ID`.
2. **App record:** in [App Store Connect → Apps](https://appstoreconnect.apple.com/apps), add a new
   iOS app with that bundle ID. The name must be unique on the App Store; the home-screen name stays
   "IzzyDrive".
3. **API key:** in App Store Connect → Users and Access → Integrations → App Store Connect API, create a
   *Team* key with the **Admin** role (cloud signing needs it). Download the `.p8` file (this is only
   possible once) and note the Key ID and Issuer ID.
4. **GitHub secrets:** in the repo's Settings → Secrets and variables → Actions, add:

   | Secret | Value |
   |---|---|
   | `APPLE_TEAM_ID` | 10-character Team ID from [developer.apple.com → Membership](https://developer.apple.com/account#MembershipDetailsCard) |
   | `ASC_KEY_ID` | Key ID of the API key |
   | `ASC_ISSUER_ID` | Issuer ID shown above the key list |
   | `ASC_KEY_P8` | Full contents of the `.p8` file, including the `BEGIN`/`END` lines |

To upload a build, run the **TestFlight** workflow from the Actions tab, or push a tag such as
`testflight-1`. Each run uploads a new build number. After Apple processes it (usually 5–30
minutes), add yourself under App Store Connect → TestFlight → Internal Testing, then install the
build from the TestFlight app on the iPhone. Internal testing doesn't need App Review.

## The Core ML model

1. Train and export with `python training/train.py`. It writes **`models/IzzyDrive.mlmodel`**
   (neural-network classifier: input `image` 224×224 RGB, labels `alert` / `low_vigilant` / `drowsy`).
2. Build. The *Compile Core ML model* build phase runs `xcrun coremlcompiler compile` on
   `models/IzzyDrive.mlmodel` and copies `IzzyDrive.mlmodelc` into the app bundle. Settings →
   *Model (developer)* shows “IzzyDrive.mlmodel (on-device)” when it is bundled. Don't also drag the
   model into the Xcode project.
3. `runDrowsinessModel(image:)` loads it once with `MLModel(contentsOf:)`, wraps it in
   `VNCoreMLModel`, runs a `VNCoreMLRequest` with `imageCropAndScaleOption = .scaleFill` on the face
   crop, and maps the top `VNClassificationObservation` to `DrowsinessPrediction`. Without a bundled
   model it falls back to random predictions so the rest of the app still runs.

To retrain, replace `models/IzzyDrive.mlmodel` and rebuild; no code changes are needed.

## How it works

### Frame pipeline (`Services/CameraManager.swift`, `Services/FrameProcessor.swift`)

1. `AVCaptureSession` captures the front wide-angle camera at 640×480, BGRA.
2. Buffers are rotated to portrait and **not mirrored**, so Vision can use orientation `.up` and the
   crop is the real (camera-view) face. Only the on-screen preview layer is mirrored (selfie view);
   `FaceBoxOverlay` mirrors the boxes to line up with it.
3. Frames are throttled to *Frames analysed per second* (default 4).
4. `VNDetectFaceRectanglesRequest` finds faces. With several faces, `FaceSelection` keeps the face it
   tracked last (overlap ≥ 0.3), else picks the largest, most centred one. The tracked face gets a
   solid box and a “Tracking” tag; others are dashed.
5. The Vision box is first adjusted to match the MediaPipe box used in `data-prep` (4.4% smaller,
   centre 1.6% of its height lower; median of 2,562 LFW photos measured with both detectors). It is
   then padded by 20% on each side and cropped. With no face (sunglasses, looking
   down, dark cabin), the full frame is used. After 2.5 s without a face, a soft “Face not detected”
   warning appears.
6. `VNDetectFaceLandmarksRequest` measures eye openness (height / width of each eye outline) on the
   tracked face. Nothing is measured without a face, or when Vision finds no eye landmarks.
7. The crop goes to `runDrowsinessModel(image:)`, which returns all three class probabilities.

### Smoothing and eye closure (`Models/SignalFilters.swift`)

- **Smoothing:** `PredictionSmoother` averages the probabilities over the last 3 s (Settings →
  Advanced). The status card and the alert engine use this average, not the latest frame.
- **Eye closure (PERCLOS):** `EyeClosureTracker` learns the driver's normal eye opening (90th
  percentile over the last 60 s) and marks the eyes closed below 50% of it. PERCLOS is the share of
  the last 30 s with closed eyes. It is unknown until there is a baseline, or when fewer than half of
  the frames had measurable eyes (sunglasses, looking away); unknown never counts as open.
- **Combining (`DrowsinessEvidence`):** with *Confirm with eye closure* on (default), a smoothed
  `drowsy` counts only if PERCLOS ≥ 30%; otherwise it becomes `low_vigilant`. Eyes closed for 2 s
  raise Stage 1 at once, without the 3 s drowsy run, and it then recovers like any Stage 1. When PERCLOS is unknown the model is used alone. Turn the check
  off in Settings to compare against the model alone.

### Speed gate (`Services/LocationService.swift`)

Inference runs only when GPS speed ≥ the threshold (default **20 mph**). Below it, or before the
first GPS fix, frames are not analysed and the screen shows **“Paused – Speed below threshold”**
(or “Waiting for GPS speed”). Pausing clears the buffer and Stages 1–2; Stage 3 stays until
acknowledged. Speed readings older than 5 s count as unknown. The gate can be turned off in
Settings for testing.

### Three-stage alerts (`Models/AlertEngine.swift`)

The engine keeps the last 10 combined labels (configurable) and times uninterrupted runs.

| Stage | Trigger (defaults) | What happens | Dismissal |
| --- | --- | --- | --- |
| 1 | `drowsy` without interruption for 3 s | Pulsing amber border + short chime + haptic | Automatic after 3 s without `drowsy` |
| 2 | Still in Stage 1 after 6 s with at least half the buffer `drowsy` | Full-screen red flash + louder repeating tone | Automatic, same rule |
| 3 | Still in Stage 2 after 8 s with at least half the buffer `drowsy` | Solid red screen + urgent repeating alarm | **Only** by tapping the screen or saying “I’m awake” |

The main Settings list has the speed gate, alerts, check-ins and the eye-closure check; every timing and threshold is under Settings → *Advanced*. Tones are synthesised with
`AVAudioEngine`, so there are no audio assets.

### Check-ins, battery, background

- **Check-in:** every 20 min (0 = off) a “Still with me?” banner appears, optionally with a soft
  chime. Without a tap within 30 s of driving it escalates to Stage 1, which stays until the banner
  is tapped. Check-ins wait while the speed gate is paused.
- **Battery:** hidden normally; at ≤ 20% a centred battery badge appears on the main and
  monitoring screens.
- **Session timer:** always visible while monitoring; the main screen shows the last session.
- **Background:** the app uses the `audio` and `location` background modes and an active
  `playAndRecord` audio session, so speed tracking, check-ins and alert sounds keep running when the
  screen locks or you switch apps. **iOS does not allow camera capture in the background**, so face
  analysis pauses until IzzyDrive is back on screen (a banner says so). Keep the app open and the
  screen on (*Keep screen awake* is on by default) while driving.
- **Low light:** detection depends on the front camera. At night it gets less reliable and falls
  back to the full frame more often. A note in Settings explains this.

## Info.plist

`IzzyDrive/Resources/Info.plist` contains:

| Key | Why |
| --- | --- |
| `NSCameraUsageDescription` | Front camera for drowsiness detection |
| `NSMicrophoneUsageDescription` | Listening for “I’m awake” |
| `NSSpeechRecognitionUsageDescription` | On-device recognition of “I’m awake” |
| `NSLocationWhenInUseUsageDescription` | Speed gate |
| `NSLocationAlwaysAndWhenInUseUsageDescription` | Speed gate while in the background |
| `UIBackgroundModes` = `audio`, `location` | Alerts and speed tracking with the screen locked |

## Project layout

```
ios/
├── IzzyDrive.xcodeproj
├── IzzyDrive/
│   ├── App/         IzzyDriveApp, RootView (launch → main)
│   ├── ML/          DrowsinessModel.swift  ← runDrowsinessModel(image:) (Core ML + Vision)
│   ├── Models/      AlertEngine, FaceSelection, AppSettings, DrowsinessClass
│   ├── Services/    Camera, FrameProcessor, Location, Battery, Audio, AlertSoundPlayer,
│   │                WakeWordListener, MonitoringController
│   ├── Views/       Launch, Main, Monitoring, Settings, overlays
│   ├── Utilities/
│   └── Resources/   Info.plist, Assets.xcassets
└── IzzyDriveTests/  AlertEngine and FaceSelection unit tests
```

IzzyDrive is a supplement, not a substitute for rest.
