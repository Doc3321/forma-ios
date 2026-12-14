import SwiftUI

/// Notifications: friend requests, challenges, PRs and coach changes, grouped Today / Earlier, with "mark all read".
struct TodayNotificationsView: View {
    @State private var list = Resource<[TodayNotification]>("/api/notifications/")
    @State private var marking = false

    private var items: [TodayNotification] { list.value ?? [] }
    private var unread: Int { items.filter { !$0.isRead }.count }
    private var todayItems: [TodayNotification] { items.filter { Calendar.current.isDateInToday($0.createdAt) } }
    private var earlierItems: [TodayNotification] { items.filter { !Calendar.current.isDateInToday($0.createdAt) } }

    var body: some View {
        List {
            if let error = list.error, list.value == nil {
                Section { ErrorBanner(text: error) }
            }
            if list.value == nil && list.error == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            } else if items.isEmpty && list.error == nil {
                ContentUnavailableView("No notifications yet", systemImage: "bell.slash",
                                       description: Text("Friend requests, challenges, records and coach updates show up here."))
                    .listRowBackground(Color.clear)
            } else {
                if unread > 0 {
                    Text("\(unread) unread").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                }
                if !todayItems.isEmpty {
                    Section { ForEach(todayItems) { n in row(n) } } header: { Text("Today") }
                }
                if !earlierItems.isEmpty {
                    Section { ForEach(earlierItems) { n in row(n) } } header: { Text("Earlier") }
                }
            }
            // Is push reaching this iPhone, and why not; plus the test button.
            NotificationStatusSection()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Notifications")
        .toolbar {
            if unread > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Mark all read") {
                        marking = true
                        Task {
                            await Toaster.shared.run(nil) { try await API.shared.post("/api/notifications/read-all") }
                            marking = false
                        }
                    }
                    .disabled(marking)
                    .accessibilityIdentifier("notifications.markAll")
                }
            }
        }
        .live(list, every: 30)
    }

    @ViewBuilder private func row(_ n: TodayNotification) -> some View {
        if let route = TodayRoute.from(link: n.link), route != .notifications {
            NavigationLink { route.view } label: { TodayNotificationRow(n: n) }
        } else {
            TodayNotificationRow(n: n)
        }
    }
}

private struct TodayNotificationRow: View {
    let n: TodayNotification

    private var kind: (symbol: String, color: Color) {
        switch n.type {
        case "FriendRequest": ("person.badge.plus", Theme.accent)
        case "FriendAccepted": ("person.2.fill", Theme.accent)
        case "ChallengeInvite", "ChallengeFinished": ("trophy.fill", Theme.run)
        case "PersonalRecord": ("medal.fill", Theme.strength)
        case "CoachAdjustment", "CoachProposal": ("sparkles", Theme.food)
        case "SessionReminder": ("alarm.fill", Theme.run)
        case "MorningBrief": ("sun.max.fill", Theme.strength)
        case "WeeklyReview": ("calendar", Theme.accent)
        case "Test": ("bell.badge.fill", Theme.accent)
        default: ("bell.fill", .secondary)
        }
    }

    private var when: String {
        Calendar.current.isDateInToday(n.createdAt) ? n.createdAt.clock : n.createdAt.formatted(.dateTime.day().month(.abbreviated))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(kind.color)
                .frame(width: 34, height: 34)
                .background(kind.color.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(n.title).font(.subheadline.weight(n.isRead ? .medium : .semibold))
                    Spacer(minLength: 6)
                    Text(when).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(n.body).font(.subheadline).foregroundStyle(.secondary)
            }
            if !n.isRead {
                Circle().fill(Theme.accent).frame(width: 9, height: 9).padding(.top, 6).accessibilityLabel(Text("Unread"))
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
