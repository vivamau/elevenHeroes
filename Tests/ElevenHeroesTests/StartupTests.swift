import Foundation
import Testing
@testable import ElevenHeroes

struct StartupTests {
    @Test @MainActor func bootstrapLoadsADatabaseAndRestoresASavedCareer() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let saveURL = folder.appending(path: "season.json")
        // First launch: install the database and start a fictional career.
        let first = GameStore(saveURL: saveURL)
        first.generateCareerData()
        #expect(first.start(1))
        // Add teams after the first launch so the next launch must reload them.
        _ = try FootballDatabase(url: first.databaseURL, writable: true).generate(.team, count: 2)
        // The next launch must restore the career and the database asynchronously.
        let reopened = await GameStore.bootstrap(saveURL: saveURL)
        #expect(reopened.error == nil)
        #expect(reopened.season?.selectedClub == 1)
        #expect(reopened.season?.demo == true)
        #expect(FileManager.default.fileExists(atPath: reopened.databaseURL.path))
        #expect(reopened.databaseClubs.count == 2)
    }

    @Test @MainActor func bootstrapReportsAnUnreadableSaveButStillPreparesTheDatabase() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let saveURL = folder.appending(path: "season.json")
        try Data("not a career".utf8).write(to: saveURL)
        let store = await GameStore.bootstrap(saveURL: saveURL)
        #expect(store.season == nil)
        #expect(store.error?.contains("saved season") == true)
        #expect(FileManager.default.fileExists(atPath: store.databaseURL.path))
    }

    @Test func startupWorkRunsOffTheMainActor() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let saveURL = folder.appending(path: "season.json")
        // Compiling this at all proves Startup.load is isolated from the store
        // and its result is Sendable across the task boundary.
        let result = await Task.detached { Startup.load(saveURL: saveURL) }.value
        #expect(result.season == nil)
        #expect(result.error == nil)
        #expect(FileManager.default.fileExists(atPath: saveURL.deletingLastPathComponent().appending(path: "db.sqlite").path))
    }
}