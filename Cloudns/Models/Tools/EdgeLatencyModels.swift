import Foundation

// MARK: - Edge Latency & Jitter Models

public struct EdgeLatencyPing: Identifiable, Equatable, Sendable {
    public let id: Int
    /// Round-trip time; `0` on a failed round.
    public let latencyMs: Double
    /// HTTP status of the probe, `0` when no response arrived.
    public let httpStatus: Int

    public var isSuccess: Bool { httpStatus != 0 }

    public init(id: Int, latencyMs: Double, httpStatus: Int) {
        self.id = id
        self.latencyMs = latencyMs
        self.httpStatus = httpStatus
    }
}

public struct EdgeLatencyResult: Equatable, Sendable {
    public let pings: [EdgeLatencyPing]
    public let minMs: Double
    public let maxMs: Double
    public let avgMs: Double
    public let jitterMs: Double
    public let packetLossPercent: Double
    /// `Server` header of the last answered probe, when sent.
    public let serverHeader: String?
    public let isCloudflareEdge: Bool

    public init(
        pings: [EdgeLatencyPing],
        minMs: Double,
        maxMs: Double,
        avgMs: Double,
        jitterMs: Double,
        packetLossPercent: Double,
        serverHeader: String? = nil,
        isCloudflareEdge: Bool = false
    ) {
        self.pings = pings
        self.minMs = minMs
        self.maxMs = maxMs
        self.avgMs = avgMs
        self.jitterMs = jitterMs
        self.packetLossPercent = packetLossPercent
        self.serverHeader = serverHeader
        self.isCloudflareEdge = isCloudflareEdge
    }
}
