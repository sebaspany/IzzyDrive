import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationView {
            Form {
                speedSection
                alertSection
                checkInSection
                detectionSection
                displaySection
                modelSection
                lowLightSection
                aboutSection
                Section {
                    Button("Reset to defaults", role: .destructive) { confirmReset = true }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Reset all settings?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { settings.resetToDefaults() }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var metric: Bool { settings.useMetricUnits }

    private var speedSection: some View {
        Section {
            Toggle("Pause below speed threshold", isOn: $settings.speedGateEnabled)
            Stepper(value: $settings.speedThresholdMph, in: 5...80, step: 5) {
                LabeledValue("Speed threshold", Formatting.threshold(settings.speedThresholdMph, metric: metric))
            }
            .disabled(!settings.speedGateEnabled)
            Toggle("Show speed in km/h", isOn: $settings.useMetricUnits)
        } header: {
            Text("Speed gate")
        } footer: {
            Text("Drowsiness detection only runs at or above this speed. Turn the gate off to test while parked.")
        }
    }

    private var alertSection: some View {
        Section {
            Toggle("Alert sound", isOn: $settings.alertSoundEnabled)
            HStack {
                Image(systemName: "speaker.fill")
                Slider(value: $settings.alertVolume, in: 0.2...1)
                Image(systemName: "speaker.wave.3.fill")
            }
            .foregroundColor(Theme.secondaryText)
            .disabled(!settings.alertSoundEnabled)
            Toggle("Haptics", isOn: $settings.hapticsEnabled)
            Toggle("“I’m awake” wake word", isOn: $settings.wakeWordEnabled)
        } header: {
            Text("Alerts")
        } footer: {
            Text("Stage 3 always needs a tap on the red screen. With the wake word on you can also say “I’m awake” (on-device speech recognition only). Alert volume is relative to the system volume.")
        }
    }

    private var checkInSection: some View {
        Section {
            Stepper(value: $settings.checkInIntervalMinutes, in: 0...120, step: 5) {
                LabeledValue("Check-in every",
                             settings.checkInIntervalMinutes == 0 ? "Off" : "\(settings.checkInIntervalMinutes) min")
            }
            Picker("Check-in style", selection: $settings.checkInStyle) {
                ForEach(CheckInStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .disabled(!settings.checkInsEnabled)
            Stepper(value: $settings.checkInResponseSeconds, in: 10...120, step: 5) {
                LabeledValue("Escalate after", "\(settings.checkInResponseSeconds) s")
            }
            .disabled(!settings.checkInsEnabled)
        } header: {
            Text("Periodic check-in")
        } footer: {
            Text("Shows a “Still with me?” banner that needs a tap. No response escalates to Stage 1. Set to 0 to turn off.")
        }
    }

    private var detectionSection: some View {
        Section {
            Stepper(value: $settings.inferenceFramesPerSecond, in: 1...15) {
                LabeledValue("Frames analysed per second", "\(settings.inferenceFramesPerSecond)")
            }
            Stepper(value: $settings.predictionBufferSize, in: 5...10) {
                LabeledValue("Prediction buffer", "\(settings.predictionBufferSize) frames")
            }
            Stepper(value: $settings.stage1DrowsyFrames, in: 2...settings.predictionBufferSize) {
                LabeledValue("Stage 1 after", "\(settings.stage1DrowsyFrames) drowsy frames")
            }
            Stepper(value: $settings.stage2EscalationSeconds, in: 2...30, step: 1) {
                LabeledValue("Stage 2 after", "\(Int(settings.stage2EscalationSeconds)) s more")
            }
            Stepper(value: $settings.stage3EscalationSeconds, in: 2...30, step: 1) {
                LabeledValue("Stage 3 after", "\(Int(settings.stage3EscalationSeconds)) s more")
            }
            Stepper(value: $settings.recoveryFrames, in: 2...settings.predictionBufferSize) {
                LabeledValue("Dismiss after", "\(settings.recoveryFrames) alert frames")
            }
            Stepper(value: $settings.faceLostWarningSeconds, in: 1...10, step: 0.5) {
                LabeledValue("Face-lost warning", String(format: "%.1f s", settings.faceLostWarningSeconds))
            }
            Stepper(value: $settings.facePaddingPercent, in: 0...50, step: 5) {
                LabeledValue("Face crop padding", "\(settings.facePaddingPercent)%")
            }
        } header: {
            Text("Detection & alert stages")
        } footer: {
            Text("Stages 1 and 2 clear automatically after enough Alert / Low Vigilant frames in a row. Keep the face padding at 20% to match the training data.")
        }
        .onChange(of: settings.predictionBufferSize) { size in
            settings.stage1DrowsyFrames = min(settings.stage1DrowsyFrames, size)
            settings.recoveryFrames = min(settings.recoveryFrames, size)
        }
    }

    private var displaySection: some View {
        Section {
            Toggle("Keep screen awake while monitoring", isOn: $settings.keepScreenAwake)
            Toggle("Show face boxes", isOn: $settings.showFaceBoxes)
        } header: {
            Text("Display")
        } footer: {
            Text("iOS stops the camera while the screen is locked or another app is in front. Keep IzzyDrive on screen while driving for continuous detection.")
        }
    }

    private var modelSection: some View {
        Section {
            LabeledValue("Model",
                         PlaceholderModel.isTrainedModelBundled
                             ? "IzzyDrive.mlmodelc bundled"
                             : "Placeholder (random)")
            Picker("Placeholder output", selection: $settings.placeholderSimulation) {
                ForEach(PlaceholderSimulation.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
        } header: {
            Text("Model (developer)")
        } footer: {
            Text("Predictions come from the placeholder runDrowsinessModel(image:) until it is replaced with the Core ML model. “Always drowsy” walks through all three alert stages.")
        }
    }

    private var lowLightSection: some View {
        Section {
            Label {
                Text("Face detection relies on the front camera. At night or in very low light, detection gets less reliable and IzzyDrive falls back to the full frame. A dim cabin light or a phone mount facing ambient light helps. IR / night-vision is not available on iPhone front cameras.")
                    .font(.footnote)
            } icon: {
                Image(systemName: "moon.stars.fill").foregroundColor(Theme.accent)
            }
        } header: {
            Text("Night & low light")
        }
    }

    private var aboutSection: some View {
        Section {
            Label("All processing stays on this device. No data is uploaded.", systemImage: "lock.shield.fill")
                .font(.footnote)
            Label("Supplement, not a substitute for rest.", systemImage: "bed.double.fill")
                .font(.footnote)
        } header: {
            Text("About")
        }
    }
}

/// Title on the left, value on the right (LabeledContent is iOS 16+).
private struct LabeledValue: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundColor(Theme.secondaryText)
                .monospacedDigit()
        }
    }
}
