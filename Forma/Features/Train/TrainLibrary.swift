import Foundation
import Observation

/// Finds exercises by name or any other name they're known by, in English or Hebrew and in any word order.
/// Same rules as web/src/lib/train/exercise-search.ts.
enum TrainExerciseSearch {
    /// Lower-case, single-spaced, hyphens and slashes as spaces, no geresh or niqqud: typing never has to be exact.
    static func normalize(_ text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.value {
            case 0x0591...0x05BD, 0x05BF...0x05C7, 0x27, 0x22, 0x05F3, 0x05F4, 0x2018, 0x2019, 0x60: continue
            case 0x2D, 0x5F, 0x2F, 0x05BE: out.append(" ")
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// 0 = exactly that name, 1 = starts with it, 2 = holds it as typed, 3 = holds every word; nil = no match.
    static func rank(name: String, aliases: [String], query: String) -> Int? {
        let q = normalize(query)
        let names = ([name] + aliases).map(normalize)
        guard q.split(separator: " ").allSatisfy({ word in names.contains { $0.contains(word) } }) else { return nil }
        if names.contains(q) { return 0 }
        if names.contains(where: { $0.hasPrefix(q) }) { return 1 }
        return names.contains { $0.contains(q) } ? 2 : 3
    }

    /// Best matches first; an empty query keeps the list as it is.
    static func search(_ list: [TrainExercise], _ query: String) -> [TrainExercise] {
        guard !normalize(query).isEmpty else { return list }
        return list.enumerated()
            .compactMap { index, ex in rank(name: ex.name, aliases: ex.aliases ?? [], query: query).map { (rank: $0, index: index, ex: ex) } }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.ex)
    }
}

/// The exercise library, kept on this iPhone: searching it is instant and works without a connection, and results
/// never change under the finger while an answer is on its way.
@MainActor @Observable
final class TrainLibrary {
    static let shared = TrainLibrary()
    private(set) var exercises: [TrainExercise] = []
    private(set) var error: String?
    private(set) var loading = false

    private static var fileURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("forma-exercises.json")
    }

    init() {
        if !Config.demo, let url = Self.fileURL, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([TrainExercise].self, from: data) {
            exercises = saved
        }
    }

    func load() async {
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            exercises = try await API.shared.get("/api/exercises/?query=", as: [TrainExercise].self)
            error = nil
            save()
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// An exercise just created: in the list at once.
    func insert(_ exercise: TrainExercise) {
        guard !exercises.contains(where: { $0.id == exercise.id }) else { return }
        exercises.append(exercise)
        exercises.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        save()
    }

    /// An own exercise with this name, if there is one already.
    func own(named name: String) -> TrainExercise? {
        let n = TrainExerciseSearch.normalize(name)
        return exercises.first { $0.isCustom == true && TrainExerciseSearch.normalize($0.name) == n }
    }

    private func save() {
        guard !Config.demo, let url = Self.fileURL, let data = try? JSONEncoder().encode(exercises) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
