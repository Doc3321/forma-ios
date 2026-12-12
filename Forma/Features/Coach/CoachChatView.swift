import SwiftUI
import UIKit

/// The top-level coach chat (spec §9), presented as a sheet from Coach, Today and session screens. Streams replies
/// over SSE, renders every card type, and keeps working (cards, logging) when the AI is off.
struct CoachChatView: View {
    @State private var store: CoachChatStore
    @State private var draft = ""
    @State private var showThreads = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(context: CoachChatContext? = nil) {
        _store = State(initialValue: CoachChatStore(context: context))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if let banner = store.aiStatus?.bannerText { aiBanner(banner) }
                        if store.messages.isEmpty && !store.loading { starters }
                        ForEach(store.messages) { m in
                            CoachMessageRow(message: m, store: store, isLast: m.id == store.messages.last?.id) { reply in send(reply) }
                                .id(m.id)
                        }
                        if let e = store.error { ErrorBanner(text: e) }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .refreshable { if let t = store.threadId { await store.open(t) } else { await store.start() } }
                .onChange(of: scrollKey) { _, _ in
                    if reduceMotion { proxy.scrollTo("bottom", anchor: .bottom) } else { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) } }
                }
            }
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { composer }
            .navigationTitle(store.threads.first { $0.id == store.threadId }?.title ?? String(localized: "Coach"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close"))
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { showThreads = true } label: { Image(systemName: "list.bullet") }
                        .accessibilityLabel(Text("Conversations"))
                    Button { store.newThread() } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel(Text("New conversation"))
                        .disabled(store.isStreaming)
                }
            }
            .sheet(isPresented: $showThreads) { CoachThreadListView(store: store) }
            .task { await store.start() }
        }
        .environment(\.layoutDirection, CoachL10n.isHebrew ? .rightToLeft : .leftToRight)
    }

    /// Changes whenever new content arrives, so the list follows the stream.
    private var scrollKey: String {
        let last = store.messages.last
        let textCount = last?.blocks.reduce(0) { n, b in if case .text(let t) = b { return n + t.count }; return n + 1 } ?? 0
        return "\(store.messages.count)-\(textCount)-\(store.statusLabel ?? "")-\(last?.quickReplies.count ?? 0)"
    }

    private func send(_ text: String) {
        store.send(text)
    }

    // MARK: Pieces

    private func aiBanner(_ text: String) -> some View {
        Label(text, systemImage: "bolt.slash.fill")
            .font(.footnote.weight(.medium))
            .foregroundStyle(CoachStyle.load)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CoachStyle.load.opacity(0.12), in: .rect(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    private var starters: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                .font(.largeTitle).foregroundStyle(CoachStyle.accent)
                .accessibilityHidden(true)
            Text("Ask your coach").font(.title2.weight(.bold))
            Text("Plans, swaps, workouts and why your body feels the way it does. Every change waits for your OK.")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(store.starters(), id: \.self) { s in
                Button { send(s) } label: {
                    HStack {
                        Text(s).multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.forward").font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: .rect(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Sends this to the coach"))
            }
        }
        .padding(.top, 12)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let ctx = store.context, let label = ctx.label {
                HStack(spacing: 6) {
                    Image(systemName: "paperclip").font(.caption)
                    Text("About: \(label)").font(.caption.weight(.semibold)).lineLimit(1)
                    Button { store.context = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(Text("Remove context"))
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .foregroundStyle(CoachStyle.accent)
                .background(CoachStyle.accent.opacity(0.12), in: .capsule)
            }
            HStack(alignment: .bottom, spacing: 8) {
                // Dictation comes from the system keyboard's microphone; nothing extra to wire up.
                TextField(String(localized: "Message the coach"), text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($focused)
                    .submitLabel(.send)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .accessibilityIdentifier("coach.input")
                Button {
                    if store.phase == .sending { store.cancel() } else {
                        let text = draft
                        draft = ""
                        send(text)
                    }
                } label: {
                    Image(systemName: store.phase == .sending ? "stop.fill" : "arrow.up")
                        .font(.body.weight(.bold))
                        .frame(width: 36, height: 36)
                        .foregroundStyle(.white)
                        .background(CoachStyle.accent, in: .circle)
                }
                .buttonStyle(.plain)
                .disabled(store.phase == .recovering || (store.phase == .idle && draft.trimmed.isEmpty))
                .opacity(store.phase == .idle && draft.trimmed.isEmpty ? 0.4 : 1)
                .accessibilityLabel(store.phase == .sending ? Text("Stop the reply") : Text("Send"))
                .padding(4)
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

// MARK: - Message row

struct CoachMessageRow: View {
    let message: CoachMessage
    let store: CoachChatStore
    let isLast: Bool
    var onReply: (String) -> Void

    var body: some View {
        if message.isUser {
            HStack {
                Spacer(minLength: 48)
                CoachMarkdownText(text: message.plainText)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background(CoachStyle.accent, in: .rect(cornerRadius: 20, style: .continuous))
                    .accessibilityLabel(Text("You: \(message.plainText)"))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(message.blocks.enumerated()), id: \.offset) { _, block in
                    CoachBlockView(block: block, store: store)
                }
                if message.state == "streaming" {
                    if isLast, let label = store.statusLabel {
                        CoachShimmer(text: label)
                    } else if message.blocks.isEmpty {
                        CoachShimmer(text: String(localized: "Thinking…"))
                    }
                }
                if message.state == "interrupted" {
                    Label("Stopped", systemImage: "stop.circle").font(.caption).foregroundStyle(.secondary)
                } else if message.state == "failed" {
                    Label("The reply failed. Try again.", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Theme.urgent)
                }
                if isLast && !store.isStreaming && !message.quickReplies.isEmpty {
                    CoachQuickReplies(items: message.quickReplies, onTap: onReply)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Renders one block of an assistant message.
struct CoachBlockView: View {
    let block: CoachBlock
    let store: CoachChatStore

    var body: some View {
        switch block {
        case .text(let t):
            CoachMarkdownText(text: t)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.background.secondary, in: .rect(cornerRadius: 20, style: .continuous))
        case .session(let s): CoachSessionCardView(session: s)
        case .proposal(let p): CoachProposalCardView(proposal: p)
        case .week(let p, let w): CoachWeekCardView(proposal: p, week: w)
        case .workout(let w): CoachWorkoutCardView(card: w)
        case .metric(let m): CoachMetricCardView(card: m)
        case .readiness(let r): CoachReadinessCardView(card: r)
        case .safety(let s): CoachSafetyCardView(card: s)
        case .memory(let m): CoachMemoryChipView(memory: m)
        case .checkin(let date): CoachCheckinCardView(date: date)
        case .rpe(let a): CoachRpePromptView(activity: a)
        case .unknown: EmptyView()
        }
    }
}

/// Markdown (bold, italics, links, lists kept as written) via AttributedString.
struct CoachMarkdownText: View {
    let text: String

    var body: some View {
        Text(Self.render(text))
            .font(.body)
            .multilineTextAlignment(.leading)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    static func render(_ s: String) -> AttributedString {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: s, options: opts)) ?? AttributedString(s)
    }
}

/// One-line status while a tool runs ("Checking your load…").
struct CoachShimmer: View {
    let text: String
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .opacity(dim ? 0.45 : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Up to 4 pill buttons under the last assistant message.
struct CoachQuickReplies: View {
    let items: [String]
    var onTap: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    Button { onTap(item) } label: {
                        Text(item).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                    }
                    .buttonStyle(.glass)
                    .accessibilityHint(Text("Sends this reply"))
                }
            }
        }
    }
}

// MARK: - Threads

struct CoachThreadListView: View {
    let store: CoachChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Button {
                    store.newThread()
                    dismiss()
                } label: { Label("New conversation", systemImage: "square.and.pencil") }
                ForEach(store.threads) { t in
                    Button {
                        Task { await store.open(t.id) }
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(t.title ?? String(localized: "Conversation")).font(.headline).lineLimit(1)
                                Spacer()
                                if let d = t.updatedAt ?? t.createdAt { Text(d.ago).font(.caption).foregroundStyle(.secondary) }
                            }
                            if let p = t.lastMessagePreview { Text(p).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                        }
                        .foregroundStyle(.primary)
                    }
                    .listRowBackground(t.id == store.threadId ? CoachStyle.accent.opacity(0.1) : nil)
                    .swipeActions {
                        Button(role: .destructive) { Task { await store.delete(t.id) } } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
            .overlay { if store.threads.isEmpty { EmptyState(symbol: "bubble.left.and.bubble.right", title: String(localized: "No conversations yet"), detail: String(localized: "Ask the coach anything to start one.")) } }
            .navigationTitle("Conversations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await store.reloadThreads() }
        }
    }
}

// MARK: - Entry point

/// "Ask coach" / "Ask about this session": a button that opens the chat sheet, shown only to users who have the
/// coach (owner). Pass a context to attach the screen's session.
struct CoachAskButton: View {
    var context: CoachChatContext? = nil
    var style: Style = .icon
    enum Style { case icon, wide }

    @State private var open = false
    @State private var availability = CoachAvailability.shared

    var body: some View {
        Group {
            if availability.available {
                switch style {
                case .icon:
                    Button { open = true } label: { Image(systemName: "bubble.left.and.text.bubble.right") }
                        .accessibilityLabel(context == nil ? Text("Ask coach") : Text("Ask about this session"))
                case .wide:
                    Button { open = true } label: {
                        Label(context == nil ? String(localized: "Ask coach") : String(localized: "Ask about this session"),
                              systemImage: "bubble.left.and.text.bubble.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .task { await availability.check() }
        .sheet(isPresented: $open) { CoachChatView(context: context) }
    }
}
