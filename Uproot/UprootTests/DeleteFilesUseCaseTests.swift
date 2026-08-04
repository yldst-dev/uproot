import Foundation
import Synchronization
import Testing
@testable import Uproot

private struct StubInspector: PathInspecting {
    var sizes: [String: Int64] = [:]
    var deny: [String: CleanerError] = [:]

    func inspect(_ path: String) throws -> ResidualFile {
        if let error = deny[path] {
            throw error
        }
        return ResidualFile(path: path, category: .cache, size: sizes[path] ?? 0)
    }
}

private final class StubRemover: FileRemover, @unchecked Sendable {
    let state = Mutex<(removed: [String], fail: [String: String])>(([], [:]))

    init(fail: [String: String] = [:]) {
        state.withLock { $0.fail = fail }
    }

    var removed: [String] {
        state.withLock { $0.removed }
    }

    func removeAll(_ paths: [String], allowPermanent: Bool, notify: ProgressHandler?) async -> [DeletionOutcome] {
        var outcomes: [DeletionOutcome] = []
        for path in paths {
            var outcome = DeletionOutcome(path: path)
            let failure = state.withLock { $0.fail[path] }
            if let failure {
                outcome.error = failure
            } else {
                state.withLock { $0.removed.append(path) }
            }
            outcomes.append(outcome)
            notify?(.item(outcome))
        }
        return outcomes
    }
}

private final class StubRecorder: DeletionRecording, @unchecked Sendable {
    let entries = Mutex<[ResidualFile]>([])
    let error: CleanerError?

    init(error: CleanerError? = nil) {
        self.error = error
    }

    func record(_ entries: [ResidualFile]) throws -> String {
        if let error {
            throw error
        }
        self.entries.withLock { $0 = entries }
        return "/tmp/deletion-log.json"
    }
}

@Suite struct DeleteFilesUseCaseTests {
    @Test func rejectsEmptySelection() async throws {
        let useCase = DeleteFilesUseCase(inspector: StubInspector(), remover: StubRemover(), recorder: StubRecorder())
        do {
            _ = try await useCase.execute(paths: [])
            Issue.record("expected emptySelection")
        } catch let error as CleanerError {
            #expect(error == .emptySelection)
        }
    }

    @Test func skipsProtectedAndRecordsOnlyTargets() async throws {
        let inspector = StubInspector(
            sizes: ["~/Library/Caches/com.example.app": 1000],
            deny: ["/System/Library/Fonts": .protectedPath("/System/Library/Fonts")]
        )
        let remover = StubRemover()
        let recorder = StubRecorder()
        let useCase = DeleteFilesUseCase(inspector: inspector, remover: remover, recorder: recorder)

        let report = try await useCase.execute(paths: [
            "/System/Library/Fonts",
            "~/Library/Caches/com.example.app",
        ])

        #expect(report.deletedCount == 1)
        #expect(report.failedCount == 1)
        #expect(report.freedBytes == 1000)
        let recorded = recorder.entries.withLock { $0 }
        #expect(recorded.count == 1)
        #expect(recorded.first?.path == "~/Library/Caches/com.example.app")
        #expect(remover.removed.count == 1)

        let protectedError = report.outcomes.first { $0.path == "/System/Library/Fonts" }?.error
        #expect(protectedError == DeleteFilesUseCase.reason(CleanerError.protectedPath("/System/Library/Fonts")))
    }

    @Test func reportsRemovalFailure() async throws {
        let inspector = StubInspector(sizes: ["/Library/Caches/com.example.app": 42])
        let remover = StubRemover(fail: ["/Library/Caches/com.example.app": "operation not permitted"])
        let useCase = DeleteFilesUseCase(inspector: inspector, remover: remover, recorder: StubRecorder())

        let report = try await useCase.execute(paths: ["/Library/Caches/com.example.app"])
        #expect(report.deletedCount == 0)
        #expect(report.failedCount == 1)
        #expect(report.freedBytes == 0)
        #expect(report.outcomes.first?.error == "operation not permitted")
    }

    @Test func deduplicatesPaths() async throws {
        let path = "/Library/Caches/com.example.app"
        let inspector = StubInspector(sizes: [path: 100])
        let remover = StubRemover()
        let useCase = DeleteFilesUseCase(inspector: inspector, remover: remover, recorder: StubRecorder())

        let report = try await useCase.execute(paths: [path, path, path])
        #expect(remover.removed.count == 1)
        #expect(report.deletedCount == 1)
        #expect(report.freedBytes == 100)
    }

    @Test func failsWhenLogCannotBeWritten() async throws {
        let inspector = StubInspector(sizes: ["/Library/Caches/x": 1])
        let remover = StubRemover()
        let useCase = DeleteFilesUseCase(
            inspector: inspector,
            remover: remover,
            recorder: StubRecorder(error: .journalFailed("disk full"))
        )

        await #expect(throws: (any Error).self) {
            _ = try await useCase.execute(paths: ["/Library/Caches/x"])
        }
        #expect(remover.removed.isEmpty, "nothing may be deleted when the log cannot be written")
    }

    @Test func streamsRejectionsAndItems() async throws {
        let inspector = StubInspector(
            sizes: ["/Library/Caches/ok": 5],
            deny: ["/System/x": .protectedPath("/System/x")]
        )
        let events = Mutex<[ProgressEvent]>([])
        let useCase = DeleteFilesUseCase(inspector: inspector, remover: StubRemover(), recorder: StubRecorder())
        _ = try await useCase.execute(paths: ["/System/x", "/Library/Caches/ok"]) { event in
            events.withLock { $0.append(event) }
        }
        let itemCount = events.withLock { seen in
            seen.count { if case .item = $0 { true } else { false } }
        }
        #expect(itemCount == 2)
    }
}
