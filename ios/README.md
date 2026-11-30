# IzzyDrive for iOS

SwiftUI app that watches the driver through the front camera and raises escalating alerts when
the model sees drowsiness. Everything runs on the device: no backend, no ARKit, no data leaves
the phone.

Until training finishes, predictions come from the placeholder `runDrowsinessModel(image:)` in
`IzzyDrive/ML/DrowsinessModel.swift`. It is the only code that has to change for the real model.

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

To walk through all three alert stages without a model, open Settings → *Model (developer)* and set
*Placeholder output* to **Always drowsy** (and turn the speed gate off when parked).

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

## Dropping in the Core ML model

1. Train and export with `python training/train.py`.
2. Put the model at **`models/IzzyDrive.mlmodel`** in the repo root (next to `ios/`).
   `training/train.py` currently writes `models/IzzyDrive.mlpackage` (iOS 15 ML Program); that file
   works too, no renaming needed. `models/` is git-ignored.
3. Build. The *Compile Core ML model* build phase runs `xcrun coremlcompiler compile` on
   `models/IzzyDrive.mlmodel` (or `.mlpackage` when there is no `.mlmodel`) and copies
   `IzzyDrive.mlmodelc` into the app bundle. Settings → *Model* then shows “IzzyDrive.mlmodelc bundled”.
   Don't also drag the model into the Xcode project.
4. Replace the body of `runDrowsinessModel(image:)` with the Core ML + Vision code given in the
   comment block above it in `IzzyDrive/ML/DrowsinessModel.swift`. It loads the bundled model with
   `MLModel(contentsOf:)`, wraps it in `VNCoreMLModel`, runs a `VNCoreMLRequest` with
   `imageCropAndScaleOption = .scaleFill` on the face crop, and maps the top
   `VNClassificationObservation` (`alert` / `low_vigilant` / `drowsy`) to `DrowsinessPrediction`.

Nothing else changes: the model input is the same 224×224 RGB face crop (20% padding) that
`data-prep/` produces, and the labels match `DrowsinessClass`.

## How it works

### Frame pipeline (`Services/CameraManager.swift`, `Services/FrameProcessor.swift`)

1. `AVCaptureSession` captures the front wide-angle camera at 640×480, BGRA.
2. Buffers are rotated to portrait and **not mirrored**, so Vision can use orientation `.up` and the
   crop is the real (camera-view) face. Only the on-screen preview layer is mirrored (selfie view);
   `FaceBoxOverlay` mirrors the boxes to line up with it.
3. Frames are throttled to *Frames analysed per second* (default 5).
4. `VNDetectFaceRectanglesRequest` finds faces. With several faces, `FaceSelection` keeps the face it
   tracked last (overlap ≥ 0.3), else picks the largest, most centred one. The tracked face gets a
   solid box and a “Tracking” tag; others are dashed.
5. The tracked face is padded by 20% on each side and cropped. With no face (sunglasses, looking
   down, dark cabin), the full frame is used. After 2.5 s without a face, a soft “Face not detected”
   warning appears.
6. The crop goes to `runDrowsinessModel(image:)` on the video queue; the result is shown as the
   state + confidence bar and added to the rolling buffer.

### Speed gate (`Services/LocationService.swift`)

Inference runs only when GPS speed ≥ the threshold (default **20 mph**). Below it, or before the
first GPS fix, frames are not analysed and the screen shows **“Paused – Speed below threshold”**
(or “Waiting for GPS speed”). Pausing clears the buffer and Stages 1–2; Stage 3 stays until
acknowledged. Speed readings older than 5 s count as unknown. The gate can be turned off in
Settings for testing.

### Three-stage alerts (`Models/AlertEngine.swift`)

The engine keeps the last 8 predictions (5–10, configurable).

| Stage | Trigger (defaults) | What happens | Dismissal |
| --- | --- | --- | --- |
| 1 | 5 consecutive `drowsy` predictions | Pulsing amber border + short chime + haptic | Automatic after 6 consecutive non-drowsy predictions |
| 2 | Still in Stage 1 after 6 s with at least half the buffer `drowsy` | Full-screen red flash + louder repeating tone | Automatic, same rule |
| 3 | Still in Stage 2 after 8 s with at least half the buffer `drowsy` | Solid red screen + urgent repeating alarm | **Only** by tapping the screen or saying “I’m awake” |

All thresholds are in Settings → *Detection & alert stages*. Tones are synthesised with
`AVAudioEngine`, so there are no audio assets.

### Check-ins, battery, background

- **Check-in:** every 20 min (0 = off) a “Still with me?” banner appears, optionally with a soft
  chime. Without a tap within 30 s of driving it escalates to Stage 1, which stays until the banner
  is tapped. Check-ins wait while the speed gate is paused.
- **Battery:** the main and monitoring screens show the level and warn at ≤ 20%.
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
│   ├── ML/          DrowsinessModel.swift  ← placeholder runDrowsinessModel(image:)
│   ├── Models/      AlertEngine, FaceSelection, AppSettings, DrowsinessClass
│   ├── Services/    Camera, FrameProcessor, Location, Battery, Audio, AlertSoundPlayer,
│   │                WakeWordListener, MonitoringController
│   ├── Views/       Launch, Main, Monitoring, Settings, overlays
│   ├── Utilities/
│   └── Resources/   Info.plist, Assets.xcassets
└── IzzyDriveTests/  AlertEngine and FaceSelection unit tests
```

IzzyDrive is a supplement, not a substitute for rest.
