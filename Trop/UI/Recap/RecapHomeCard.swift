//
//  RecapHomeCard.swift
//  Trop
//

import SwiftUI

/// Takes Keep Listening's place on Home during the first week of a month,
/// opening last month's Woof Recap. `fallback` (Keep Listening) shows instead
/// when last month has no history, play history is off, or ✕ hid the card for that month.
struct RecapHomeCard<Fallback: View>: View {
    /// Both belong to Home: turning the phone moves this card to another column,
    /// which makes a new one.
    @Binding var hasHistory: Bool
    @Binding var showsRecap: Bool
    @ViewBuilder let fallback: Fallback

    @Environment(SettingsStore.self) private var settings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("recap.dismissedMonth") private var dismissedMonth = ""

    /// Days at the start of a month that the card shows.
    static var visibleDays: Int { 7 }
    private static var height: CGFloat { 132 }
    private static var radius: CGFloat { 22 }

    /// Landscape has little height, and the largest text needs the whole width.
    private var pupWidth: CGFloat {
        if dynamicTypeSize.isAccessibilitySize { return 0 }
        return verticalSizeClass == .compact ? 72 : 126
    }

    private let interval = RecapService.lastMonth()

    /// "2026-09": the recap month the card is for.
    private var monthKey: String {
        let parts = Calendar.current.dateComponents([.year, .month], from: interval.start)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)"
    }

    private var isInWindow: Bool {
        Calendar.current.component(.day, from: Date()) <= Self.visibleDays
    }

    private var showsCard: Bool {
        isInWindow && hasHistory && dismissedMonth != monthKey && settings.trackPlayHistory
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsCard {
                card
                    .padding(.horizontal, DesignTokens.screenHPadding)
                    .padding(.bottom, DesignTokens.sectionGap)
                    .transition(.opacity)
            } else {
                fallback
                    .transition(.opacity)
            }
        }
        .task(id: PlaySync.shared.changes) {
            guard isInWindow, dismissedMonth != monthKey else { return }
            let found = await RecapService.hasHistory(in: interval)
            withAnimation(.smooth(duration: 0.35)) { hasHistory = found }
        }
    }

    private var card: some View {
        let look = colorScheme == .dark ? WoofLook.dark : WoofLook.light
        let month = RecapService.monthName(interval)
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        return Button { showsRecap = true } label: {
            VStack(alignment: .leading, spacing: DesignTokens.cardInnerSpacing) {
                Text("Your \(month) recap is ready")
                    .font(.bricolage(21, relativeTo: .title3))
                Text("Your time, top song and new badges")
                    .font(.subheadline)
            }
            .foregroundStyle(look.ink)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 16)
            .padding(.leading, pupWidth == 0 ? 16 : pupWidth + 12)
            .padding(.trailing, 48)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
            // Only its top part fits, so it looks out over the card's edge.
            .background(alignment: .topLeading) {
                if pupWidth > 0 {
                    StandingPup()
                        .frame(width: pupWidth, height: pupWidth / StandingPup.aspect)
                        .padding(6)
                }
            }
            .background(look.ground)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(ZoomPressStyle(scale: 0.98))
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(.smooth(duration: 0.3)) { dismissedMonth = monthKey }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(look.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(ZoomPressStyle())
            .accessibilityLabel("Hide the \(month) recap")
        }
    }
}
