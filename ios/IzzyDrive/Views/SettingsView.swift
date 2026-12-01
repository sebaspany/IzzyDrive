import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    init() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Theme.background)
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [.foregroundColor: UIColor(Theme.ink)]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        if #unavailable(iOS 16) {
            UITableView.appearance().backgroundColor = .clear
        }
    }

    var body: some View {
        NavigationView {
            Form {
                speedSection
                alertSection
                checkInSection
                eyeCheckSection
                displaySection
                Section {
                    NavigationLink {
                        AdvancedSettingsView()
                    } label: {
                        Label("Advanced", systemImage: "slider.horizontal.3")
                    }
                } footer: {
                    Text("Timing of the alert stages, smoothing, eye-closure tuning and model test output.")
                }
                .listRowBackground(Theme.surface)
                lowLightSection
                aboutSection
                Section {
                    Button("Reset to defaults", role: .destructive) { confirmReset = true }
                }
                .listRowBackground(Theme.surface)
            }
            .themedForm()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(.body.weight(.semibold))
                        .foregroundColor(Theme.accentDark)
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
            SectionHeader("Speed gate")
        } footer: {
            Text("Drowsiness detection only runs at or above this speed. Turn the gate off to test while parked.")
        }
        .listRowBackground(Theme.surface)
    }

    private var alertSection: some View {
        Section {
            Toggle("Alert sound", isOn: $settings.alertSoundEnabled)
            HStack {
                Image(systemName: "speaker.fill")
                Slider(value: $settings.alertVolume, in: 0.2...1)
                Image(systemName: "speaker.wave.3.fill")
            }
            .foregroundColor(Theme.accentDark)
            .disabled(!settings.alertSoundEnabled)
            Toggle("Haptics", isOn: $settings.hapticsEnabled)
            Toggle("“I’m awake” wake word", isOn: $settings.wakeWordEnabled)
        } header: {
            SectionHeader("Alerts")
        } footer: {
            Text("Stage 3 always needs a tap on the red screen. With the wake word on you can also say “I’m awake” (on-device speech recognition only). Alert volume is relative to the system volume.")
        }
        .listRowBackground(Theme.surface)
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
            SectionHeader("Periodic check-in")
        } footer: {
            Text("Shows a “Still with me?” banner that needs a tap. No response escalates to Stage 1. Set to 0 to turn off.")
        }
        .listRowBackground(Theme.surface)
    }

    private var eyeCheckSection: some View {
        Section {
            Toggle("Confirm with eye closure", isOn: $settings.eyeClosureCheckEnabled)
            Stepper(value: $settings.perclosThresholdPercent, in: 5...80, step: 5) {
                LabeledValue("Eyes closed at least", "\(settings.perclosThresholdPercent)% of time")
            }
            .disabled(!settings.eyeClosureCheckEnabled)
        } header: {
            SectionHeader("Eye-closure check")
        } footer: {
            Text("When on, a drowsy result from the model only counts if your eyes were closed for at least this share of the last \(settings.perclosWindowSeconds) s, or have stayed closed for \(Formatting.seconds(settings.longClosureSeconds)). Eyes closed that long raise an alert on their own. Turn it off to see the model alone.")
        }
        .listRowBackground(Theme.surface)
    }

    private var displaySection: some View {
        Section {
            Toggle("Keep screen awake while monitoring", isOn: $settings.keepScreenAwake)
            Toggle("Show face boxes", isOn: $settings.showFaceBoxes)
        } header: {
            SectionHeader("Display")
        } footer: {
            Text("iOS stops the camera while the screen is locked or another app is in front. Keep IzzyDrive on screen while driving for continuous detection.")
        }
        .listRowBackground(Theme.surface)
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
            SectionHeader("Night & low light")
        }
        .listRowBackground(Theme.surface)
    }

    private var aboutSection: some View {
        Section {
            Label("All processing stays on this device. No data is uploaded.", systemImage: "lock.shield.fill")
                .font(.footnote)
            Label("Supplement, not a substitute for rest.", systemImage: "bed.double.fill")
                .font(.footnote)
        } header: {
            SectionHeader("About")
        }
        .listRowBackground(Theme.surface)
    }
}

/// Tuning knobs most drivers never need; kept off the main Settings list.
private struct AdvancedSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Stepper(value: $settings.smoothingSeconds, in: 0...10, step: 0.5) {
                    LabeledValue("Average status over", Formatting.seconds(settings.smoothingSeconds))
                }
                Stepper(value: $settings.stage1DrowsySeconds, in: 1...15, step: 0.5) {
                    LabeledValue("Stage 1 after drowsy for", Formatting.seconds(settings.stage1DrowsySeconds))
                }
                Stepper(value: $settings.stage2EscalationSeconds, in: 2...30, step: 1) {
                    LabeledValue("Stage 2 after", "\(Int(settings.stage2EscalationSeconds)) s more")
                }
                Stepper(value: $settings.stage3EscalationSeconds, in: 2...30, step: 1) {
                    LabeledValue("Stage 3 after", "\(Int(settings.stage3EscalationSeconds)) s more")
                }
                Stepper(value: $settings.recoverySeconds, in: 1...15, step: 0.5) {
                    LabeledValue("Dismiss after alert for", Formatting.seconds(settings.recoverySeconds))
                }
            } header: {
                SectionHeader("Alert stages")
            } footer: {
                Text("The status shown is the model’s output averaged over the last few seconds. Stage 1 needs drowsy evidence for the whole period; Stages 1 and 2 clear after you look alert for the dismiss time.")
            }
            .listRowBackground(Theme.surface)

            Section {
                Stepper(value: $settings.perclosWindowSeconds, in: 10...120, step: 5) {
                    LabeledValue("Measure over", "\(settings.perclosWindowSeconds) s")
                }
                Stepper(value: $settings.eyeClosedRatioPercent, in: 20...80, step: 5) {
                    LabeledValue("Closed below", "\(settings.eyeClosedRatioPercent)% of normal")
                }
                Stepper(value: $settings.longClosureSeconds, in: 0.5...6, step: 0.5) {
                    LabeledValue("Long eye closure", Formatting.seconds(settings.longClosureSeconds))
                }
            } header: {
                SectionHeader("Eye closure")
            } footer: {
                Text("Your normal eye opening is learned from the first minute of each session. Eyes count as closed when they open less than this share of normal.")
            }
            .listRowBackground(Theme.surface)
            .disabled(!settings.eyeClosureCheckEnabled)

            Section {
                Stepper(value: $settings.inferenceFramesPerSecond, in: 1...15) {
                    LabeledValue("Frames analysed per second", "\(settings.inferenceFramesPerSecond)")
                }
                Stepper(value: $settings.predictionBufferSize, in: 5...20) {
                    LabeledValue("Recent predictions kept", "\(settings.predictionBufferSize) frames")
                }
                Stepper(value: $settings.faceLostWarningSeconds, in: 1...10, step: 0.5) {
                    LabeledValue("Face-lost warning", Formatting.seconds(settings.faceLostWarningSeconds))
                }
                Stepper(value: $settings.facePaddingPercent, in: 0...50, step: 5) {
                    LabeledValue("Face crop padding", "\(settings.facePaddingPercent)%")
                }
            } header: {
                SectionHeader("Detection")
            } footer: {
                Text("Keep the face padding at 20% to match the training data.")
            }
            .listRowBackground(Theme.surface)

            Section {
                LabeledValue("Model", DrowsinessModel.statusText)
                Picker("Test output", selection: $settings.modelTestMode) {
                    ForEach(ModelTestMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            } header: {
                SectionHeader("Model (developer)")
            } footer: {
                Text("Keep Test output off while driving so the trained model makes the predictions. “Always drowsy” walks through all three alert stages while parked when the eye-closure check is off.")
            }
            .listRowBackground(Theme.surface)
        }
        .themedForm()
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SectionHeader: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote.weight(.bold))
            .foregroundColor(Theme.accentDark)
    }
}

private extension View {
    func themedForm() -> some View {
        hiddenScrollBackground()
            .background(Theme.background.ignoresSafeArea())
            .foregroundColor(Theme.ink)
            .tint(Theme.accent)
    }

    /// Lets the cream background show through the Form (iOS 16+; iOS 15 uses UITableView appearance).
    @ViewBuilder
    func hiddenScrollBackground() -> some View {
        if #available(iOS 16.0, *) {
            scrollContentBackground(.hidden)
        } else {
            self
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
