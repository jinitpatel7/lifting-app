import CryptoKit
import Foundation
import ImageIO

struct BodyweightTrendPoint: Identifiable {
    let entry: BodyweightEntry
    let smoothedKilograms: Double?
    var id: UUID { entry.id }
}

enum BodyweightTrend {
    static func points(_ entries: [BodyweightEntry], through end: WorkoutDate? = nil) -> [BodyweightTrendPoint] {
        let ordered = entries.filter { entry in end.map { entry.localDate <= $0 } ?? true }.sorted { $0.localDate < $1.localDate }
        var first = 0
        return ordered.enumerated().map { index, entry in
            while ordered[first].localDate.distance(to: entry.localDate) >= 7 { first += 1 }
            let window = ordered[first...index]
            let average = window.count < 2 ? nil : window.reduce(0.0) { $0 + $1.mass.kilograms / Double(window.count) }
            return BodyweightTrendPoint(entry: entry, smoothedKilograms: average)
        }
    }
}

extension TrainingRepository {
    func saveBodyweightTarget(_ kgPerWeek: Double?) throws {
        guard kgPerWeek?.isFinite != false else {
            throw TrainingDataError.invalidRecord("Enter a valid weekly rate of change.")
        }
        try commit { $0.bodyweightTargetKgPerWeek = kgPerWeek }
    }
}

extension TrainingRecords {
    func progressPhotoDate(_ photo: DevicePhotoReference) -> WorkoutDate? {
        if case .session(let id) = photo.subject {
            return sessions.first { $0.id == id }?.localDate ?? photo.localDate
        }
        return photo.subject == nil ? photo.localDate : nil
    }

    func progressPhotos(on day: WorkoutDate) -> [DevicePhotoReference] {
        photos.filter { progressPhotoDate($0) == day }
    }

    var progressPhotoDates: [WorkoutDate] { Set(photos.compactMap(progressPhotoDate)).sorted() }
}

extension TrainingRepository {
    func linkProgressPhotos(_ identifiers: [String], on day: WorkoutDate, sessionID: UUID? = nil) throws {
        let subject = sessionID.map(PhotoSubject.session)
        let date: WorkoutDate
        if let sessionID {
            guard let session = records.sessions.first(where: { $0.id == sessionID && $0.completedAt != nil }) else {
                throw TrainingDataError.unknownRecord("Choose a finished workout for these photos.")
            }
            date = session.localDate
        } else {
            date = day
        }
        let locations = identifiers.map { PhotoLocation.photoLibrary(localIdentifier: $0) }
        guard !locations.isEmpty, locations.allSatisfy(\.isValid) else {
            throw TrainingDataError.invalidRecord("Choose an image with a device photo reference.")
        }
        try commit { next in
            for location in locations {
                let alreadyLinked = next.photos.contains { photo in
                    photo.location == location && photo.subject == subject && next.progressPhotoDate(photo) == date
                }
                if !alreadyLinked { next.photos.append(DevicePhotoReference(location: location, subject: subject, localDate: date)) }
            }
        }
    }

    func unlinkProgressPhoto(_ id: UUID) throws {
        guard let photo = records.photos.first(where: { $0.id == id }), records.progressPhotoDate(photo) != nil else { return }
        try commit { $0.photos.removeAll { $0.id == id } }
    }

    /// Points an existing link at another photo, or the same one chosen again.
    func replaceProgressPhoto(_ id: UUID, with identifier: String) throws {
        let location = PhotoLocation.photoLibrary(localIdentifier: identifier)
        guard location.isValid, let index = records.photos.firstIndex(where: { $0.id == id }) else {
            throw TrainingDataError.invalidRecord("Choose an image with a device photo reference.")
        }
        let old = records.photos[index], day = records.progressPhotoDate(old)
        guard old.location != location else { return }
        let linked = records.photos.contains { $0.location == location && $0.subject == old.subject && records.progressPhotoDate($0) == day }
        try commit {
            if linked { $0.photos.remove(at: index) }
            else { $0.photos[index] = DevicePhotoReference(id: id, location: location, subject: old.subject, createdAt: old.createdAt, localDate: old.localDate) }
        }
    }
}

extension TrainingFiles {
    var photoCopies: ProgressPhotoCopies { ProgressPhotoCopies(directory: directory.appendingPathComponent("PhotoCopies", isDirectory: true)) }
}

/// Small copies of linked photos, so they show without access to the Photos library.
/// They sit outside the training records, so accounts, backups and shared files never include them.
struct ProgressPhotoCopies: Sendable {
    static let longEdge = 1600
    let directory: URL

    /// Named after the photo, so two links to the same photo share a copy.
    func url(for location: PhotoLocation) -> URL? {
        guard case .photoLibrary(let identifier) = location else { return nil }
        let name = SHA256.hash(data: Data(identifier.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name + ".jpg")
    }

    /// Shrinks the photo and saves it without its location or camera details.
    func save(_ original: Data, for location: PhotoLocation) throws {
        guard let url = url(for: location), let image = Self.image(CGImageSourceCreateWithData(original as CFData, nil), longEdge: Self.longEdge) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let output = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Left out of iCloud and computer backups too: these photos stay on this device.
        var folder = directory, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #if os(iOS)
        try (output as Data).write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try (output as Data).write(to: url, options: .atomic)
        #endif
    }

    func image(for location: PhotoLocation, longEdge: Int) -> CGImage? { url(for: location).flatMap { Self.image(at: $0, longEdge: longEdge) } }

    static func image(at url: URL, longEdge: Int) -> CGImage? { image(CGImageSourceCreateWithURL(url as CFURL, nil), longEdge: longEdge) }

    func prune(keeping photos: [DevicePhotoReference]) {
        let kept = Set(photos.compactMap { url(for: $0.location)?.lastPathComponent })
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func image(_ source: CGImageSource?, longEdge: Int) -> CGImage? {
        guard let source else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longEdge] as CFDictionary)
    }
}
