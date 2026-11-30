import SwiftUI

/// The Train tab: every sport behind one calm entry point, each with this week's number (web: /move).
struct MoveView: View {
    @State private var dashboard = Resource<TrainDashboard>("/api/dashboard")
    @State private var session = TrainActiveSession.shared
    @State private var reschedule = Resource<TrainProposal>(TrainRescheduleAPI.proposalPath)

    private struct Sport: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let hint: LocalizedStringKey
        let symbol: String
        let color: Color
    }

    private let sports: [Sport] = [
        Sport(id: "gym", title: "Gym", hint: "Routines, sets and PRs", symbol: "dumbbell.fill", color: Theme.strength),
        Sport(id: "run", title: "Run", hint: "GPS runs, plans and coach", symbol: "figure.run", color: Theme.run),
        Sport(id: "ride", title: "Ride", hint: "Outdoor rides and trainer sessions", symbol: "figure.outdoor.cycle", color: Theme.ride),
        Sport(id: "hoops", title: "Hoops", hint: "Shooting, drills and court sessions", symbol: "basketball.fill", color: Theme.hoops),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Pick a sport")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                if let w = session.workout {
                    NavigationLink { TrainActiveWorkoutView() } label: { TrainActiveBanner(workout: w) }
                        .buttonStyle(.plain)
                }

                if let p = reschedule.value, !p.moves.isEmpty {
                    TrainRescheduleBanner(proposal: p, card: true)
                }

                VStack(spacing: 0) {
                    NavigationLink { TrainHistoryView() } label: {
                        hubRow(symbol: "clock.arrow.circlepath", title: "History", hint: "Everything you finished, every sport")
                    }
                    Divider().padding(.leading, 62)
                    NavigationLink { TrainCalendarView() } label: {
                        hubRow(symbol: "calendar", title: "Calendar", hint: "Planned and done, week by week")
                    }
                }
                .buttonStyle(.plain)
                .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))

                ForEach(sports) { sport in
                    NavigationLink { destination(sport.id) } label: { card(sport) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("move.\(sport.id)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Train")
        .live(every: 60) {
            await dashboard.load()
            reschedule.path = TrainRescheduleAPI.proposalPath
            await reschedule.load()
        }
        .task { await session.refreshActive() }
    }

    @ViewBuilder
    private func destination(_ id: String) -> some View {
        switch id {
        case "run": RunHomeView()
        case "ride": RideHomeView()
        case "hoops": HoopsHomeView()
        default: TrainHomeView()
        }
    }

    private func stat(_ id: String) -> String? {
        guard let d = dashboard.value else { return nil }
        switch id {
        case "gym": return String(localized: "\(d.strengthWeek?.workouts ?? 0) this week")
        case "run": return String(localized: "\(Units.trim(d.runningWeek?.distanceKm ?? 0, 1)) km this week")
        case "ride": return String(localized: "\(Units.trim(d.ridingWeek?.distanceKm ?? 0, 1)) km this week")
        default: return String(localized: "\((d.week ?? []).filter { $0.hoops == true }.count) this week")
        }
    }

    private func hubRow(symbol: String, title: LocalizedStringKey, hint: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            TrainIconChip(symbol: symbol)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(hint).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 62)
        .contentShape(.rect)
    }

    private func card(_ s: Sport) -> some View {
        VStack(alignment: .leading) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.title2.weight(.bold))
                    Text(s.hint).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
            }
            Spacer(minLength: 16)
            Text(stat(s.id) ?? " ")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .background {
            ZStack(alignment: .bottomTrailing) {
                LinearGradient(colors: [s.color, s.color.mix(with: .black, by: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: s.symbol)
                    .font(.system(size: 110))
                    .foregroundStyle(.white.opacity(0.14))
                    .offset(x: 18, y: 22)
            }
        }
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "Workout in progress" with a live clock; opens the logger.
struct TrainActiveBanner: View {
    let workout: TrainWorkout

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Workout in progress").font(.footnote.weight(.medium)).opacity(0.85)
                Text(workout.name).font(.headline).lineLimit(1)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(Durations.clock(max(0, ctx.date.timeIntervalSince(workout.startDate))))
                    .font(.headline.monospacedDigit())
            }
            Image(systemName: "play.fill")
                .frame(width: 42, height: 42)
                .background(.white.opacity(0.22), in: .circle)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(Theme.strength.gradient, in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Resume")
    }
}
