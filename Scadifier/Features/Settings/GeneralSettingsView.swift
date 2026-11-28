import SwiftUI

struct GeneralSettingsView: View {
    @AppStorage(PreferenceKey.appearance) private var appearance = AppAppearance.system

    @AppStorage(PreferenceKey.tabSize) private var tabSize = TabSize.standard

    var body: some View {
        Form {
            Picker("Appearance:", selection: $appearance) {
                ForEach(AppAppearance.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            LabeledContent("Tab width:") {
                HStack(spacing: 8) {
                    // A step of one gives a tick, and a stop, for each width.
                    Slider(
                        value: Binding(
                            get: { Double(tabSize) },
                            set: { tabSize = Int($0.rounded()) }
                        ),
                        in: Double(TabSize.range.lowerBound)...Double(TabSize.range.upperBound),
                        step: 1
                    )
                    .labelsHidden()
                    .accessibilityLabel("Tab width")
                    .accessibilityValue("\(tabSize) spaces")
                    Text("\(tabSize)")
                        .monospacedDigit()
                        .frame(width: 12, alignment: .trailing)
                }
            }
        }
        .padding()
    }
}

#Preview {
    GeneralSettingsView()
}
