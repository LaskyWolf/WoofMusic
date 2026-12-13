//
//  TabHeaderView.swift
//  Trop
//
//  Created by 686udjie on 18/08/2026.
//

import SwiftUI

/// Shared large-title header with notifications, history and account buttons, used by the
/// four tabs, with the tab's filters below. In landscape they share one row, so the page
/// keeps its height. `path` is the tab's navigation stack.
struct TabHeaderView<Filters: View>: View {
    @Environment(SettingsStore.self) private var settings
    private let account = AccountState.shared
    let title: String
    @Binding var path: NavigationPath
    /// Shows a "+" button when set (Library: new playlist).
    var onAdd: (() -> Void)?
    /// Shows the Incognito button when set (Search).
    var incognito: Binding<Bool>?
    /// Shows the sleeping pup instead of the title (Home).
    var isOffline = false
    @ViewBuilder let filters: Filters
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private let activity = ActivityStore.shared

    private var isLandscape: Bool { verticalSizeClass == .compact }
    /// As tall as `FilterChipBar`, so the row is the same height on tabs without filters.
    private var rowHeight: CGFloat { DesignTokens.controlHeight + 16 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                titleView
                if isLandscape {
                    inlineFilters
                } else {
                    Spacer()
                }
                buttons
            }
            .padding(.horizontal, DesignTokens.screenHPadding)
            .padding(.vertical, isLandscape ? 0 : 8)
            .frame(minHeight: isLandscape ? rowHeight : nil)
            if !isLandscape { filters }
        }
    }

    private var titleView: some View {
        ZStack(alignment: .leading) {
            if isOffline {
                OfflineTitle()
                    .transition(offlineTransition)
            } else {
                Text(title.localized)
                    .font(isLandscape ? .title2 : .largeTitle)
                    .fontWeight(.bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .transition(.opacity)
            }
        }
        // The filters take what the title leaves.
        .layoutPriority(1)
        .animation(.smooth(duration: 0.35), value: isOffline)
    }

    /// The filters scroll in from under the title and out under the icons.
    private var inlineFilters: some View {
        ZStack(alignment: .leading) {
            // Takes the width without filters too, so the icons stay on the right.
            Color.clear.frame(height: 0)
            filters.mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: DesignTokens.screenHPadding)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: DesignTokens.screenHPadding)
                }
            }
        }
    }

    private var buttons: some View {
        // 36 pt icons with 12 pt between them, so they don't crowd. Each takes taps on 44 pt.
        HStack(spacing: 12) {
            if let onAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .foregroundStyle(.secondary)
                        .headerIcon()
                }
                .buttonStyle(IconPressStyle(motion: .plusTurn))
                .accessibilityLabel("New Playlist")
            }
            if let incognito { incognitoButton(incognito) }
            if account.isLoggedIn { notificationsButton }

            Button { path.append(DetailRoute.history) } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
                    .headerIcon()
            }
            .buttonStyle(IconPressStyle(motion: .clockBack))
            .accessibilityLabel("History")

            AccountButtonView(
                isLoggedIn: account.isLoggedIn,
                accountImageUrl: account.accountImageUrl,
                onTap: { path.append(DetailRoute.settings) }
            )
            .accessibilityLabel("Account")
        }
    }

    private func incognitoButton(_ incognito: Binding<Bool>) -> some View {
        Button { incognito.wrappedValue.toggle() } label: {
            Image(systemName: "eyeglasses")
                .glyphMotion(incognito.wrappedValue ? .glassesOn : .glassesOff, trigger: incognito.wrappedValue)
                .foregroundStyle(incognito.wrappedValue ? AnyShapeStyle(settings.accentColor) : AnyShapeStyle(.secondary))
                .headerIcon()
        }
        .buttonStyle(IconPressStyle())
        .accessibilityLabel(incognito.wrappedValue ? "Turn Off Incognito" : "Turn On Incognito")
        .sensoryFeedback(.selection, trigger: incognito.wrappedValue)
    }

    /// Rings when activity arrives, with a badge for the unseen count.
    private var notificationsButton: some View {
        Button { path.append(DetailRoute.activity) } label: {
            Image(systemName: "bell")
                .glyphMotion(.bellRing, trigger: activity.arrivals)
                .foregroundStyle(.secondary)
                .headerIcon { unseenBadge.animation(.snappy, value: activity.unseen) }
        }
        .buttonStyle(IconPressStyle())
        .accessibilityLabel(Self.notificationsLabel(unseen: activity.unseen))
    }

    private var offlineTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.7, anchor: .leading).combined(with: .opacity)
    }

    /// Hidden at zero, not removed: it clears while Notifications covers this header,
    /// and a removal there could leave it on screen.
    private var unseenBadge: some View {
        let count = activity.unseen
        return Text(Self.badgeText(count))
            .font(.caption2.bold().monospacedDigit())
            .contentTransition(.numericText(value: Double(count)))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .frame(minWidth: 16, minHeight: 16)
            .background(settings.accentColor, in: .capsule)
            .scaleEffect(count > 0 ? 1 : 0.01)
            .opacity(count > 0 ? 1 : 0)
            .offset(x: 2, y: -2)
            .accessibilityHidden(true)
    }

    /// The badge shows 1 to 9, then "9+". At zero it shows "1" while it fades out.
    static func badgeText(_ count: Int) -> String {
        count > 9 ? "9+" : "\(max(count, 1))"
    }

    static func notificationsLabel(unseen: Int) -> String {
        unseen > 0 ? "Notifications, \(unseen) new" : "Notifications"
    }
}

extension View {
    /// In landscape, a column at the left of the page's list. Each scrolls on its own.
    /// The list is the same view with and without the column, so it keeps its state on rotation.
    func sideColumn<Side: View>(
        isShown: Bool,
        width: CGFloat = DesignTokens.sideColumnWidth,
        @ViewBuilder side: () -> Side
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if isShown {
                ScrollView { side() }
                    .scrollIndicators(.hidden)
                    .frame(width: width)
            }
            self
        }
    }

    /// Pins a tab's header (title and filter chips) over the top edge.
    /// The content scrolls under it, faded out by a gradient of the page colour.
    func tabHeader<Header: View>(@ViewBuilder _ header: () -> Header) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0, content: header)
                .background {
                    LinearGradient(
                        stops: [
                            .init(color: Color(.systemBackground).opacity(0.92), location: 0),
                            .init(color: Color(.systemBackground).opacity(0.7), location: 0.6),
                            .init(color: Color(.systemBackground).opacity(0), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    // Past the chips, so the fade ends below them, not on them.
                    .padding(.bottom, -24)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
                }
        }
    }
}

private extension View {
    /// A 36 pt header icon that takes taps on 44 pt, with an optional badge at its top corner.
    func headerIcon(@ViewBuilder badge: () -> some View = { EmptyView() }) -> some View {
        font(.title3)
            .frame(width: 36, height: 36)
            .overlay(alignment: .topTrailing, content: badge)
            .tapArea(outset: 4)
    }
}
