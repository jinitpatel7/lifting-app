import Foundation
import ImageIO
import XCTest
@testable import SetlineData

final class BodyweightProgressTests: XCTestCase {
    func testHistoricalAverageUsesOnlyRecordedLocalDaysAndUpdatesAfterCorrection() throws {
        func reading(_ key: String, _ kilograms: Double) throws -> BodyweightEntry {
            let day = try XCTUnwrap(WorkoutDate(key))
            return BodyweightEntry(localDate: day, createdAt: day.calendarDate, updatedAt: day.calendarDate,
                mass: try XCTUnwrap(Mass(kilograms)))
        }
        var readings = try [reading("2026-11-08", 78), reading("2026-11-03", 82),
            reading("2026-11-01", 80), reading("2026-11-15", 81)]
        XCTAssertEqual(BodyweightTrend.points(readings).map(\.smoothedKilograms), [nil, 81, 80, nil])
        readings[1].mass = try XCTUnwrap(Mass(84))
        let cutoff = try XCTUnwrap(WorkoutDate("2026-11-08"))
        let corrected = BodyweightTrend.points(readings, through: cutoff)
        XCTAssertEqual(corrected.map(\.smoothedKilograms), [nil, 82, 81])
        XCTAssertEqual(corrected.last?.entry.mass.kilograms, 78)
    }

    func testTargetsAndDeviceLinksPersistWithTheirActualWorkoutDate() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineProgress-\(UUID())")
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = TrainingFiles(directory: directory)
            let store = try TrainingRepository(files: files, catalog: [])
            let day = try XCTUnwrap(WorkoutDate("2026-11-18"))
            let prev = day.offset(-1)
            let start = day.calendarDate.addingTimeInterval(12 * 3600)
            let rate = -2 * WeightUnit.lb.kilogramsPerUnit
            try store.saveBodyweightTarget(rate)
            XCTAssertThrowsError(try store.saveBodyweightTarget(.infinity))
            try store.saveBodyweight(try XCTUnwrap(Mass(80)), on: day)
            let readingID = store.records.bodyweight(on: day)?.id
            try store.saveBodyweight(try XCTUnwrap(Mass(79)), on: day)
            let session = try store.startEmptySession(at: start, timeZone: .gmt)
            XCTAssertThrowsError(try store.linkProgressPhotos(["asset/local"], on: prev, sessionID: session.id))
            try store.finishSession(session.id, at: start.addingTimeInterval(1))
            try store.linkProgressPhotos(["asset/local", "asset/local"], on: prev, sessionID: session.id)
            try store.linkProgressPhotos(["asset/local"], on: prev)
            try store.addPhotoReference(DevicePhotoReference(location: .appFile(relativePath: "legacy.jpg"), subject: .session(session.id)))

            let reopened = try TrainingRepository(files: files, catalog: [])
            XCTAssertEqual(reopened.records.bodyweightTargetKgPerWeek, rate)
            XCTAssertEqual(reopened.records.bodyweight(on: day)?.id, readingID)
            XCTAssertEqual(reopened.records.bodyweight(on: day)?.mass.kilograms, 79)
            XCTAssertEqual(reopened.records.progressPhotoDates, [prev, day])
            let dateLinks = reopened.records.progressPhotos(on: prev)
            let workoutLinks = reopened.records.progressPhotos(on: day)
            XCTAssertEqual(dateLinks.count, 1)
            XCTAssertEqual(workoutLinks.map(\.subject), [.session(session.id), .session(session.id)])
            XCTAssertEqual(workoutLinks.first?.localDate, day)
            try reopened.unlinkProgressPhoto(try XCTUnwrap(dateLinks.first?.id))
            try reopened.saveBodyweightTarget(nil)
            let final = try files.loadUserData()
            XCTAssertEqual(final.progressPhotoDates, [day])
            XCTAssertEqual(final.progressPhotos(on: day), workoutLinks)
            XCTAssertNil(final.bodyweightTargetKgPerWeek)
        }
    }

    @MainActor func testPhotoCopiesAreSmallStrippedAndFollowTheirLinks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SetlineCopies-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = TrainingFiles(directory: directory), store = try TrainingRepository(files: files), copies = files.photoCopies
        let day = try XCTUnwrap(WorkoutDate("2026-11-18"))
        func location(_ id: String) -> PhotoLocation { .photoLibrary(localIdentifier: id) }

        // A sideways 3000 x 2000 photo with a location in it.
        let context = try XCTUnwrap(CGContext(data: nil, width: 3000, height: 2000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let original = NSMutableData(), writer = try XCTUnwrap(CGImageDestinationCreateWithData(original, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try XCTUnwrap(context.makeImage()), [kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.0, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        XCTAssertThrowsError(try copies.save(Data("not a photo".utf8), for: location("A/L0/001")))
        try copies.save(original as Data, for: location("A/L0/001"))
        try copies.save(original as Data, for: location("B/L0/001"))
        let saved = try XCTUnwrap(copies.image(for: location("A/L0/001"), longEdge: 4000))
        XCTAssertEqual([saved.width, saved.height], [1067, 1600])
        XCTAssertEqual(copies.image(for: location("A/L0/001"), longEdge: 400)?.height, 400)
        let file = try XCTUnwrap(copies.url(for: location("A/L0/001")))
        let details = CGImageSourceCopyPropertiesAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(file as CFURL, nil)), 0, nil) as? [CFString: Any]
        XCTAssertNil(details?[kCGImagePropertyGPSDictionary])

        func exists(_ id: String) -> Bool { copies.url(for: location(id)).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
        try store.linkProgressPhotos(["A/L0/001", "B/L0/001"], on: day)
        try store.linkProgressPhotos(["A/L0/001"], on: day.offset(1))
        try store.unlinkProgressPhoto(try XCTUnwrap(store.records.progressPhotos(on: day).first).id)
        XCTAssertTrue(exists("A/L0/001"), "Another link still uses this copy.")
        try store.unlinkProgressPhoto(try XCTUnwrap(store.records.progressPhotos(on: day.offset(1)).first).id)
        XCTAssertFalse(exists("A/L0/001")); XCTAssertTrue(exists("B/L0/001"))

        // Choosing another photo keeps the link and replaces its copy.
        let link = try XCTUnwrap(store.records.photos.first)
        try copies.save(original as Data, for: location("C"))
        try store.replaceProgressPhoto(link.id, with: "C")
        XCTAssertEqual(store.records.photos.map(\.id), [link.id])
        XCTAssertEqual(store.records.progressPhotos(on: day).map(\.location), [location("C")])
        XCTAssertFalse(exists("B/L0/001")); XCTAssertTrue(exists("C"))

        // Clearing the device's data takes the copies with it.
        try store.restoreBackup(SetlineBackup.make(TrainingRecords(), settings: BackupDisplaySettings(appearance: "dark", opaque: false, unit: .kg), options: BackupOptions()))
        XCTAssertFalse(exists("C"))
    }
}
