import Foundation
import Observation

@MainActor
@Observable
final class DeletionController {
    enum Stage {
        case running
        case stopped
        case finished
        case failed
    }

    var presented = false
    var title = ""
    var message = ""
    var stage: Stage = .running
    var items: [DeletionOutcome] = []
    var report: DeletionReport?
    var done = 0
    var total = 0
    var phase: DeletionPhase?
    var stopping = false
    var trashBlocked: [String] = []

    private var task: Task<Void, Never>?
    private let makeUseCase: @MainActor () throws -> DeleteFilesUseCase
    private var onFinished: (@MainActor (DeletionReport) -> Void)?

    init(makeUseCase: @escaping @MainActor () throws -> DeleteFilesUseCase) {
        self.makeUseCase = makeUseCase
    }

    var isRunning: Bool { task != nil }

    var progress: Double {
        total == 0 ? 1 : min(Double(done) / Double(total), 1)
    }

    var phaseLabel: String {
        switch phase {
        case .prepare: String(localized: "checking each path")
        case .delete: String(localized: "removing files")
        case nil: ""
        }
    }

    func run(
        paths: [String],
        allowPermanent: Bool = false,
        title: String,
        message: String,
        onFinished: @escaping @MainActor (DeletionReport) -> Void
    ) {
        guard task == nil, !paths.isEmpty else { return }
        self.title = title
        self.message = message
        self.onFinished = onFinished
        items = []
        report = nil
        done = 0
        total = paths.count
        phase = nil
        stopping = false
        trashBlocked = []
        stage = .running
        presented = true

        task = Task { [weak self] in
            await self?.perform(paths: paths, allowPermanent: allowPermanent)
        }
    }

    func retryPermanently() {
        guard stage == .finished, !trashBlocked.isEmpty, let onFinished else { return }
        let paths = trashBlocked
        run(
            paths: paths,
            allowPermanent: true,
            title: String(localized: "Deleting permanently"),
            message: String(localized: "\(paths.count) items could not be moved to the Trash and will be removed permanently."),
            onFinished: onFinished
        )
    }

    private func perform(paths: [String], allowPermanent: Bool) async {
        do {
            let useCase = try makeUseCase()
            let (stream, continuation) = AsyncStream.makeStream(of: ProgressEvent.self)
            let consumer = Task { @MainActor [weak self] in
                for await event in stream {
                    self?.apply(event)
                }
            }
            let finished = try await useCase.execute(
                paths: paths,
                allowPermanent: allowPermanent,
                notify: { continuation.yield($0) }
            )
            continuation.finish()
            await consumer.value

            report = finished
            trashBlocked = finished.outcomes.filter(\.trashUnavailable).map(\.path)
            if Task.isCancelled {
                stage = .stopped
                title = String(localized: "Stopped")
                message = String(localized: "Anything already removed stays removed. The list below is rebuilt from disk when you continue.")
            } else {
                stage = .finished
                title = finished.failedCount > 0
                    ? String(localized: "Finished with problems")
                    : String(localized: "Finished")
                var body = String(localized: "Removed \(finished.deletedCount) items, \(Format.bytes(finished.freedBytes)) reclaimed.")
                if finished.failedCount > 0 {
                    body += " " + String(localized: "\(finished.failedCount) items could not be removed — see the list below.")
                }
                message = body
            }
            onFinished?(finished)
        } catch {
            stage = .failed
            title = String(localized: "Deletion failed")
            message = (error as? CleanerError)?.errorDescription ?? error.localizedDescription
        }
        task = nil
        stopping = false
    }

    private func apply(_ event: ProgressEvent) {
        switch event {
        case .phase(let phase, _):
            self.phase = phase
        case .item(let outcome):
            done += 1
            items.append(outcome)
        }
    }

    func stop() {
        guard let task else { return }
        stopping = true
        task.cancel()
    }

    func close() {
        presented = false
        onFinished = nil
    }
}
