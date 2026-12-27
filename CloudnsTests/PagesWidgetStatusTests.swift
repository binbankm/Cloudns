@testable import Cloudns
import Foundation
import Testing

// MARK: - Pages widget build status

@Suite("Pages Widget Status Tests")
struct PagesWidgetStatusTests {
    @Test("The widget gets the latest deployment's real stage status")
    func stageStatus() {
        let building = PagesProject(
            id: "p", name: "moemail",
            latestDeployment: PagesDeployment(id: "d", latestStage: PagesStage(name: "build", status: "Active"))
        )
        let failed = PagesProject(
            id: "q", name: "docs",
            latestDeployment: PagesDeployment(id: "e", latestStage: PagesStage(name: "deploy", status: "failure"))
        )
        #expect(building.latestDeploymentStageStatus == "active")
        #expect(failed.latestDeploymentStageStatus == "failure")
    }

    @Test("No deployment reads as unknown, never as a made-up success or active")
    func noDeployment() {
        #expect(PagesProject(id: "p", name: "new-site").latestDeploymentStageStatus == "unknown")
    }

    @Test("The App no longer writes a hard-coded Pages status")
    func noHardCodedStatus() throws {
        let source = try String(contentsOf: Self.repoFile("Cloudns/Core/Storage/WidgetSnapshotBuilder.swift"), encoding: .utf8)
        #expect(!source.contains("latestStatus: \"active\""))
        #expect(source.contains("latestStatus: project.latestDeploymentStageStatus"))
    }

    private static func repoFile(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(path)
    }
}
