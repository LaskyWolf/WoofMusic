//
//  FilterChipBar.swift
//  Trop
//
//  Created by 686udjie on 18/08/2026.
//

import SwiftUI

/// Horizontal scrollable row of capsule filter chips.
/// Replaces the duplicated chip rows in Home, Library and Search.
struct FilterChipBar<Item, ID: Hashable>: View {
    @Environment(SettingsStore.self) private var settings
    let items: [Item]
    let id: KeyPath<Item, ID>
    let title: (Item) -> String
    let isSelected: (Item) -> Bool
    let onTap: (Item) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: id) { item in
                    Button {
                        Haptics.selection()
                        onTap(item)
                    } label: {
                        Text(title(item).localized)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .frame(minHeight: DesignTokens.controlHeight)
                            .background(
                                Capsule()
                                    .fill(isSelected(item)
                                        ? settings.accentColor
                                        : Color(.systemGray5))
                            )
                            .foregroundColor(isSelected(item)
                                ? .white
                                : .primary)
                    }
                    .buttonStyle(ZoomPressStyle())
                }
            }
            .padding(.horizontal, DesignTokens.screenHPadding)
            .padding(.vertical, 8)
        }
    }
}
