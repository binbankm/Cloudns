import Combine
import Foundation
import SwiftUI

@MainActor
final class WorkerTailViewModel: BaseLoadableViewModel {
    let accountId: String
    let scriptName: String
    private let workerService: WorkerServiceProtocol

    @Published var isStreaming = false
    @Published var events: [TailTraceItem] = []
    @Published var searchText = ""
    @Published var selectedFilter = 0 // 0: All, 1: Logs Only, 2: Exceptions Only

    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var currentSessionId: String?
    private var isTaskCancelled = false
    /// Stream generation: a stopped stream's late events/errors must not
    /// leak into a stream started right after it.
    private var streamGeneration = 0
    private var pendingEvents: [TailTraceItem] = []
    private var flushTask: Task<Void, Never>?

    init(accountId: String, scriptName: String, workerService: WorkerServiceProtocol = WorkerService.shared) {
        self.accountId = accountId
        self.scriptName = scriptName
        self.workerService = workerService
        super.init()
    }

    var filteredEvents: [TailTraceItem] {
        var list = events
        if selectedFilter == 1 {
            list = list.filter { ($0.logs?.isEmpty == false) }
        } else if selectedFilter == 2 {
            list = list.filter { ($0.exceptions?.isEmpty == false) || ($0.outcome != "ok" && $0.outcome != nil) }
        }

        if searchText.isEmpty { return list }
        return list.filter { item in
            if let url = item.event?.request?.url, url.localizedStandardContains(searchText) { return true }
            if let logs = item.logs {
                for log in logs {
                    if let msgs = log.message {
                        for m in msgs where m.displayText.localizedStandardContains(searchText) {
                            return true
                        }
                    }
                }
            }
            if let exceptions = item.exceptions {
                for ex in exceptions where ex.message?.localizedStandardContains(searchText) == true {
                    return true
                }
            }
            return false
        }
    }

    func clearLogs() {
        self.events = []
        self.pendingEvents = []
    }

    func startStream(clearPrevious: Bool = true) async {
        guard !isStreaming else { return }
        errorMessage = nil
        if clearPrevious {
            self.events = []
        }
        isStreaming = true
        isTaskCancelled = false
        streamGeneration += 1
        let generation = streamGeneration

        var createdSessionId: String?
        do {
            let session = try await workerService.createWorkerTailSession(accountId: accountId, scriptName: scriptName)
            createdSessionId = session.id
            // Stopped while the session was being created: delete it instead
            // of opening a stream nobody is watching.
            guard isStreaming, !isTaskCancelled, generation == streamGeneration else {
                try? await workerService.deleteWorkerTailSession(accountId: accountId, scriptName: scriptName, tailId: session.id)
                return
            }
            self.currentSessionId = session.id
            guard let url = URL(string: session.url), url.scheme?.lowercased() == "wss", url.host != nil else {
                throw APIError.invalidURL
            }

            let task = URLSession.shared.webSocketTask(with: url, protocols: ["trace-v1"])
            self.webSocketTask = task
            task.resume()

            // Send trace-v1 filter setup
            try await task.send(.string(#"{"filters":[],"debug":false}"#))
            guard isStreaming, !isTaskCancelled, generation == streamGeneration else {
                stopStream()
                return
            }

            startReceiveLoop(for: task, generation: generation)
        } catch {
            // Do not leak this attempt's tail session, and never tear down
            // a newer stream that started while this one was connecting.
            if let sid = createdSessionId {
                if currentSessionId == sid { currentSessionId = nil }
                try? await workerService.deleteWorkerTailSession(accountId: accountId, scriptName: scriptName, tailId: sid)
            }
            guard generation == streamGeneration else { return }
            webSocketTask?.cancel(with: .goingAway, reason: nil)
            webSocketTask = nil
            if !isTaskCancelled {
                self.errorMessage = String(localized: "Failed to connect: \(error.localizedDescription)")
            }
            self.isStreaming = false
        }
    }

    private func startReceiveLoop(for task: URLSessionWebSocketTask, generation: Int) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isStreaming, !self.isTaskCancelled,
                      generation == self.streamGeneration else { break }
                do {
                    let message = try await task.receive()
                    guard generation == self.streamGeneration else { break }
                    let data: Data?
                    switch message {
                    case .string(let text):
                        data = text.data(using: .utf8)
                    case .data(let rawData):
                        data = rawData
                    @unknown default:
                        data = nil
                    }

                    if let data, let item = try? JSONDecoder().decode(TailTraceItem.self, from: data) {
                        self.pendingEvents.insert(item, at: 0)
                        if self.pendingEvents.count >= 20 {
                            self.flushPendingEvents()
                        } else {
                            self.scheduleFlush(generation: generation)
                        }
                    }
                } catch {
                    // A dropped socket ends the stream: clean up the tail
                    // session instead of leaking it until expiry, and do
                    // not touch a newer stream's state.
                    if generation == self.streamGeneration, !self.isTaskCancelled, !Task.isCancelled {
                        self.errorMessage = String(localized: "Disconnected: \(error.localizedDescription)")
                        self.teardownStream(deleteSession: true)
                    }
                    break
                }
            }
        }
    }

    /// Flushes buffered events shortly after they arrive even when the
    /// stream then goes idle (previously they waited for the next message).
    private func scheduleFlush(generation: Int) {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self, generation == self.streamGeneration else { return }
            self.flushPendingEvents()
        }
    }

    private func flushPendingEvents() {
        guard !pendingEvents.isEmpty else { return }
        var merged = pendingEvents + events
        pendingEvents = []
        if merged.count > 500 {
            merged = Array(merged.prefix(500))
        }
        events = merged
    }

    private func teardownStream(deleteSession: Bool) {
        streamGeneration += 1
        isTaskCancelled = true
        isStreaming = false
        receiveTask?.cancel()
        receiveTask = nil
        flushTask?.cancel()
        flushTask = nil
        flushPendingEvents()
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        if deleteSession, let sid = currentSessionId {
            currentSessionId = nil
            Task {
                try? await workerService.deleteWorkerTailSession(accountId: accountId, scriptName: scriptName, tailId: sid)
            }
        }
    }

    func stopStream() {
        teardownStream(deleteSession: true)
    }
}
