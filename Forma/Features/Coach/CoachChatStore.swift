import Foundation
import Observation
import UIKit

/// State for one coach conversation: loads threads and messages, streams a reply over SSE, cancels, and recovers a
/// dropped stream from the server (the server finishes the turn even when the client disconnects).
///
/// Phases: idle → sending (stream open) → idle; a failed stream goes to recovering (polling `?after=`) → idle.
@MainActor @Observable
final class CoachChatStore {
    enum Phase: Equatable { case idle, sending, recovering }

    private(set) var threads: [CoachThread] = []
    private(set) var threadId: String?
    private(set) var messages: [CoachMessage] = []
    private(set) var phase: Phase = .idle
    private(set) var statusLabel: String?
    /// The tool behind the status line (get_load, propose_week, …) for a localized chip.
    private(set) var statusTool: String?
    private(set) var aiStatus: CoachChatStatus?
    private(set) var loading = false
    var error: String?
    /// The stream's error code (key_invalid, no_credit, busy, …) when the error came from the server.
    private(set) var errorCode: String?
    /// The last message sent, for Retry.
    private var lastSent: (text: String, context: CoachChatContext?)?

    /// Context chip ("About: Thu · Intervals 6×800"), sent with the next message and then cleared.
    var context: CoachChatContext?

    private var streamTask: Task<Void, Never>?
    private var assistantId: String?
    private var placeholderId: String?
    /// The last server-known message before the current send (where `?after=` recovery starts).
    private var sendBase: String?
    private var endSeen = false

    var isStreaming: Bool { phase != .idle }

    init(context: CoachChatContext? = nil) { self.context = context }

    // MARK: Loading

    func start() async {
        loading = true
        defer { loading = false }
        aiStatus = try? await CoachAPI.status()
        do {
            threads = try await CoachAPI.threads()
            // Opening with a context starts a fresh thread; otherwise continue the latest one.
            if context == nil, threadId == nil, let latest = threads.first { await open(latest.id) }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refreshStatus() async { aiStatus = (try? await CoachAPI.status()) ?? aiStatus }

    func reloadThreads() async { threads = (try? await CoachAPI.threads()) ?? threads }

    func open(_ id: String) async {
        guard !isStreaming else { return }
        threadId = id
        messages = []
        do {
            messages = try await CoachAPI.thread(id).messages
            error = nil
            // A reply still being written server-side (e.g. after the app was closed mid-stream): follow it.
            if messages.last.map({ !$0.isUser && $0.state == "streaming" }) == true { await recover() }
        } catch { self.error = error.localizedDescription }
    }

    func newThread() {
        guard !isStreaming else { return }
        threadId = nil
        messages = []
        error = nil
    }

    func delete(_ id: String) async {
        do {
            try await CoachAPI.deleteThread(id)
            threads.removeAll { $0.id == id }
            if threadId == id { newThread() }
        } catch { Toaster.shared.show(error.localizedDescription, error: true) }
    }

    // MARK: Sending

    func send(_ raw: String) {
        let text = raw.trimmed
        guard !text.isEmpty, !isStreaming else { return }
        error = nil
        errorCode = nil
        let clientMessageId = clientId()
        let ctx = context
        context = nil
        lastSent = (text, ctx)
        let lastKnown = messages.last(where: { !$0.id.hasPrefix("local-") })?.id
        sendBase = lastKnown
        endSeen = false
        // Optimistic user bubble + an empty assistant bubble that fills as the stream arrives.
        messages.append(CoachMessage(id: "local-" + clientMessageId, role: "user", state: "complete", blocks: [.text(text)]))
        let pid = "local-a-" + clientMessageId
        placeholderId = pid
        assistantId = nil
        messages.append(CoachMessage(id: pid, role: "assistant", state: "streaming", blocks: []))
        phase = .sending
        statusLabel = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        streamTask = Task { [weak self] in
            guard let self else { return }
            do {
                let tid = try await self.ensureThread(title: String(text.prefix(60)))
                let body = CoachSendBody(text: text, clientMessageId: clientMessageId, context: ctx, locale: CoachL10n.locale)
                for try await event in CoachChatStream.events(thread: tid, body: body) {
                    self.apply(event)
                }
                // A cancelled AsyncThrowingStream just ends; cancel() owns the rest.
                if Task.isCancelled { return }
                // Closed without message_end: the turn may still be running server-side.
                if !self.endSeen { await self.recover(after: lastKnown); await self.reloadThreads(); return }
                self.finishStream()
                await self.reloadThreads()
            } catch is CancellationError {
                // cancel() handles the rest.
            } catch let e as URLError where e.code == .cancelled {
            } catch let e as APIError where e.status >= 400 && e.status < 500 && e.status != 408 && e.status != 429 {
                // The server refused the message (owner only, bad request): nothing will be persisted.
                self.dropPlaceholder()
                self.phase = .idle
                self.errorCode = e.code
                self.error = Self.errorCopy(e.code) ?? e.message
            } catch {
                // The stream died (network, timeout): the server still finishes and persists the turn.
                await self.recover(after: lastKnown)
            }
        }
    }

    /// Stop a streaming reply: close the stream, ask the server to cancel (it keeps the partial text as
    /// `interrupted`), then reload what was persisted.
    func cancel() {
        guard phase == .sending else { return }
        streamTask?.cancel()
        streamTask = nil
        let tid = threadId, aid = assistantId
        let lastKnown = sendBase
        markAssistant { $0.state = "interrupted" }
        statusLabel = nil
        phase = .recovering
        Task {
            if let tid, let aid { try? await CoachAPI.cancel(thread: tid, message: aid) }
            await self.recover(after: lastKnown, maxPolls: 3)
        }
    }

    private func ensureThread(title: String) async throws -> String {
        if let threadId { return threadId }
        let t = try await CoachAPI.newThread(title: title)
        threadId = t.id
        threads.insert(t, at: 0)
        return t.id
    }

    // MARK: Events

    func apply(_ event: CoachStreamEvent) {
        switch event {
        case .messageStart(let id, let userMessageId):
            assistantId = id
            if let pid = placeholderId, let i = messages.firstIndex(where: { $0.id == pid }) { messages[i].id = id }
            placeholderId = id
            if let uid = userMessageId, let i = messages.lastIndex(where: { $0.isUser && $0.id.hasPrefix("local-") }) { messages[i].id = uid }
        case .textDelta(let t):
            statusLabel = nil
            markAssistant { m in
                if case .text(let existing) = m.blocks.last { m.blocks[m.blocks.count - 1] = .text(existing + t) } else { m.blocks.append(.text(t)) }
            }
        case .textReplace(let t):
            statusLabel = nil
            markAssistant { m in
                let first = m.blocks.firstIndex { if case .text = $0 { return true }; return false }
                m.blocks.removeAll { if case .text = $0 { return true }; return false }
                m.blocks.insert(.text(t), at: min(first ?? m.blocks.count, m.blocks.count))
            }
        case .status(let label, let tool):
            statusLabel = label
            statusTool = tool
        case .block(let b):
            statusLabel = nil
            markAssistant { $0.blocks.append(b) }
            if case .safety = b { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
        case .quickReplies(let items):
            markAssistant { $0.quickReplies = Array(items.prefix(4)) }
        case .messageEnd(let end):
            endSeen = true
            markAssistant { m in
                m.state = end.state ?? "complete"
                if let c = end.costUsd { m.costUsd = c }
            }
            statusLabel = nil
        case .error(let e):
            statusLabel = nil
            statusTool = nil
            errorCode = e.code
            error = Self.errorCopy(e.code) ?? e.message ?? CoachL10n.pick("Something went wrong. Try again.", "משהו השתבש. נסו שוב.")
            if e.code == "ai_off" || e.code == "budget" { Task { await self.refreshStatus() } }
        }
    }

    /// Known codes get FORMA's own copy (in the app's language); the server's English message is the fallback.
    static func errorCopy(_ code: String) -> String? {
        func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }
        switch code {
        case "ai_off": return L("The AI coach is off. Cards and logging still work.", "המאמן החכם כבוי. הכרטיסים והתיעוד עדיין עובדים.")
        case "budget": return L("This month's AI budget is used up.", "תקציב ה-AI של החודש נוצל.")
        case "model_unavailable": return L("The coach is unavailable right now. Try again in a minute.", "המאמן לא זמין כרגע. נסו שוב בעוד דקה.")
        case "busy": return L("The coach is still answering your last message.", "המאמן עדיין עונה על ההודעה הקודמת.")
        case "key_invalid": return L("Anthropic rejected the AI key. Replace it in Coach settings.", "Anthropic דחתה את מפתח ה-AI. החליפו אותו בהגדרות המאמן.")
        case "key_forbidden": return L("This AI key isn't allowed to use the coach's model.", "למפתח ה-AI הזה אין הרשאה למודל של המאמן.")
        case "model_not_found": return L("The AI model the coach uses isn't available to this key.", "מודל ה-AI של המאמן לא זמין למפתח הזה.")
        case "no_credit": return L("The Anthropic account is out of credit. Add credit, then try again.", "נגמר הקרדיט בחשבון Anthropic. הוסיפו קרדיט ונסו שוב.")
        case "bad_request": return L("The AI service refused this request (a problem on our side). Try rephrasing.", "שירות ה-AI דחה את הבקשה (תקלה אצלנו). נסו לנסח אחרת.")
        case "refused": return L("The coach can't help with that one.", "המאמן לא יכול לעזור בזה.")
        case "network": return L("Connection lost.", "החיבור אבד.")
        case "internal": return L("Something went wrong on the server.", "משהו השתבש בשרת.")
        case "owner_only": return L("The coach chat is only for this server's owner.", "הצ׳אט עם המאמן זמין רק לבעלים של השרת.")
        default: return nil
        }
    }

    /// Retry: drop the failed turn's bubbles and send the same text (and context) again.
    func retryLast() {
        guard let last = lastSent, !isStreaming else { return }
        if let i = messages.lastIndex(where: \.isUser), messages[i].plainText == last.text {
            messages.removeSubrange(i...)
        }
        context = last.context
        send(last.text)
    }

    func dismissError() {
        error = nil
        errorCode = nil
    }

    private func markAssistant(_ change: (inout CoachMessage) -> Void) {
        let target = assistantId ?? placeholderId
        guard let target, let i = messages.lastIndex(where: { $0.id == target }) else { return }
        change(&messages[i])
    }

    private func finishStream() {
        markAssistant { m in if m.state == "streaming" { m.state = "complete" } }
        dropPlaceholderIfEmpty()
        statusLabel = nil
        phase = .idle
        streamTask = nil
    }

    private func dropPlaceholder() {
        if let pid = placeholderId { messages.removeAll { $0.id == pid && $0.blocks.isEmpty } }
    }

    private func dropPlaceholderIfEmpty() {
        if let target = assistantId ?? placeholderId { messages.removeAll { $0.id == target && $0.blocks.isEmpty && $0.state != "streaming" } }
    }

    // MARK: Recovery

    /// Reload everything after `after` from the server and replace the local tail with it, polling while the reply
    /// is still being written (up to ~40 s).
    func recover(after: String? = nil, maxPolls: Int = 20) async {
        guard let tid = threadId else {
            dropPlaceholder()
            errorCode = "network"
            error = CoachL10n.pick("Couldn't reach the coach. Check your connection and try again.", "לא הצלחנו להגיע למאמן. בדקו את החיבור ונסו שוב.")
            phase = .idle
            return
        }
        phase = .recovering
        statusLabel = nil
        var polls = 0
        while polls < maxPolls {
            polls += 1
            do {
                let fresh = try await CoachAPI.thread(tid, after: after).messages
                merge(fresh, after: after)
                let stillStreaming = fresh.last.map { !$0.isUser && $0.state == "streaming" } ?? false
                let haveReply = fresh.contains { !$0.isUser }
                if !stillStreaming && (haveReply || polls >= 3) { break }
            } catch {
                if polls >= 3 {
                    self.errorCode = "network"
                    self.error = CoachL10n.pick("Lost the connection. Pull down to reload the conversation.", "החיבור אבד. משכו למטה כדי לטעון את השיחה מחדש.")
                    break
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
        dropPlaceholderIfEmpty()
        phase = .idle
        streamTask = nil
    }

    private func merge(_ fresh: [CoachMessage], after: String?) {
        var head: [CoachMessage]
        if let after, let i = messages.firstIndex(where: { $0.id == after }) {
            head = Array(messages[...i])
        } else {
            head = []
        }
        let freshIds = Set(fresh.map(\.id))
        head.removeAll { freshIds.contains($0.id) }
        var tail = fresh
        // Keep the optimistic user bubble if the server hasn't stored it yet.
        if !fresh.contains(where: \.isUser), let local = messages.last(where: { $0.isUser && $0.id.hasPrefix("local-") }) {
            tail.insert(local, at: 0)
        }
        messages = head + tail
        if let last = fresh.last(where: { !$0.isUser }) { assistantId = last.id; placeholderId = last.id }
    }

    // MARK: Starters

    /// Conversation starters for the empty state (contract §1).
    func starters(now: Date = Date()) -> [String] {
        func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }
        if context != nil {
            return [L("What's this session for?", "בשביל מה האימון הזה?"), L("Swap it for something easier", "להחליף למשהו קל יותר"),
                    L("Move it to another day", "להזיז ליום אחר"), L("How did that go vs plan?", "איך זה הלך מול התוכנית?")]
        }
        if Calendar.current.component(.weekday, from: now) == 1 {
            return [L("Review my week", "סכם לי את השבוע"), L("Plan next week around my games", "תכנן את השבוע הבא סביב המשחקים"),
                    L("How should I train today?", "איך כדאי לי להתאמן היום?")]
        }
        return [L("How should I train today?", "איך כדאי לי להתאמן היום?"), L("I have a game at 20:00", "יש לי משחק ב-20:00"),
                L("Build me a 45-min shooting workout", "בנה לי אימון קליעה של 45 דקות"), L("Why is my readiness low?", "למה המוכנות שלי נמוכה?")]
    }

    /// The tool chip for the status line: localized copy and a symbol per tool; the server's label otherwise.
    static func toolChip(tool: String?, label: String?) -> (text: String, symbol: String) {
        func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }
        switch tool ?? "" {
        case "get_today": return (L("Reading today…", "קורא את היום…"), "sun.max")
        case "get_plan": return (L("Checking your plan…", "בודק את התוכנית…"), "calendar")
        case "get_load": return (L("Checking your load…", "בודק את העומס…"), "gauge.with.needle")
        case "get_metric": return (L("Looking at your trends…", "מסתכל על המגמות…"), "chart.xyaxis.line")
        case "get_recent_activities": return (L("Reading recent sessions…", "קורא אימונים אחרונים…"), "clock.arrow.circlepath")
        case "get_rules": return (L("Checking the rules…", "בודק את הכללים…"), "checklist")
        case "search_library": return (L("Searching the library…", "מחפש בספרייה…"), "magnifyingglass")
        case "get_memory": return (L("Remembering…", "נזכר…"), "brain")
        case "get_strength": return (L("Reading your strength training…", "קורא את אימוני הכוח…"), "dumbbell")
        case "get_hoops_sessions": return (L("Reading your basketball sessions…", "קורא את אימוני הכדורסל…"), "basketball")
        case "get_runs": return (L("Reading your runs…", "קורא את הריצות…"), "figure.run")
        case "propose_lower_session": return (L("Designing a leg session…", "מתכנן אימון רגליים…"), "figure.strengthtraining.functional")
        case "propose_change", "propose_session": return (L("Drafting a change…", "מנסח שינוי…"), "pencil.and.list.clipboard")
        case "propose_week": return (L("Planning the week…", "מתכנן את השבוע…"), "calendar.badge.plus")
        case "build_workout", "compose_hoops": return (L("Building the workout…", "בונה את האימון…"), "hammer")
        case "remember": return (L("Saving that…", "שומר את זה…"), "bookmark")
        default:
            if let label, !label.isEmpty, !CoachL10n.isHebrew { return (label, "sparkles") }
            return (L("Working…", "עובד על זה…"), "sparkles")
        }
    }
}

/// Whether the coach chat is available to this user (owner only). Checked once per launch, then every 10 minutes,
/// so entry buttons on Today and session screens can hide for everyone else.
@MainActor @Observable
final class CoachAvailability {
    static let shared = CoachAvailability()
    private(set) var available = false
    private var checkedAt: Date?

    func check() async {
        if let t = checkedAt, Date().timeIntervalSince(t) < 600 { return }
        checkedAt = Date()
        if Config.demo { available = true; return }
        do {
            _ = try await CoachAPI.status()
            available = true
        } catch let e as APIError {
            available = !(e.status == 403 || e.status == 404)
        } catch {
            // Offline: keep what we knew.
        }
    }
}
