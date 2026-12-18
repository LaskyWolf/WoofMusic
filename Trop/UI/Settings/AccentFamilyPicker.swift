//
//  AccentFamilyPicker.swift
//  Trop
//

import SwiftUI

/// Twelve family swatches; the family of `selection` opens underneath with every shade and its name.
/// Settings uses it for the app accent, the share card studio for the card's colour.
struct AccentFamilyPicker: View {
    let selection: String
    let pick: (AccentPreset) -> Void

    private static let familySwatch: CGFloat = 30
    private static let shadeSwatch: CGFloat = 34

    var body: some View {
        let open = AccentPreset.family(of: selection)
        VStack(spacing: 12) {
            // Two rows of six: twelve swatches in one row don't fit a phone.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 6), spacing: 10) {
                ForEach(AccentPreset.families, id: \.first) { family in
                    familyButton(family, isOpen: family == open)
                }
            }
            tray(open)
        }
        .animation(.snappy(duration: 0.25), value: selection)
    }

    private func familyButton(_ family: [AccentPreset], isOpen: Bool) -> some View {
        let first = family[0]
        return Button {
            pick(first)
        } label: {
            swatch(first, size: Self.familySwatch)
                .padding(3)
                .overlay {
                    if isOpen { Circle().strokeBorder(.primary, lineWidth: 2) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(first.name) colours")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    private func tray(_ family: [AccentPreset]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 12) {
            ForEach(family) { preset in
                Button {
                    pick(preset)
                } label: {
                    VStack(spacing: 6) {
                        swatch(preset, size: Self.shadeSwatch)
                        Text(preset.name)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.name)
                .accessibilityAddTraits(preset.name == selection ? .isSelected : [])
            }
        }
        .padding(12)
        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// A colour dot, with a check when it is the chosen accent.
    private func swatch(_ preset: AccentPreset, size: CGFloat) -> some View {
        Circle()
            .fill(preset.color)
            .frame(width: size, height: size)
            .overlay {
                if preset.name == selection {
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.38, weight: .bold))
                        .foregroundStyle(preset.color.readableInk)
                }
            }
    }
}
