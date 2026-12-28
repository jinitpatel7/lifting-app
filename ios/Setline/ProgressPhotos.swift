import AVFoundation
import Photos
import PhotosUI
import SwiftUI
import UIKit

private let photoPrivacy = "Biggz keeps a small copy on this iPhone. Accounts, backups and shared files leave it out."

@MainActor
final class ProgressPhotoAccess: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published private(set) var revision = 0

    private var watching = false

    override init() {
        super.init()
        watch()
    }

    deinit { if watching { PHPhotoLibrary.shared().unregisterChangeObserver(self) } }

    /// Registering asks for photo access, so it waits until the person has allowed it.
    private func watch() {
        guard !watching, [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite)) else { return }
        PHPhotoLibrary.shared().register(self)
        watching = true
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in self?.reload() }
    }

    func reload() {
        watch()
        revision += 1
    }
}

struct ProgressPhotoCollection: View {
    let model: TrainingModel
    let photos: [DevicePhotoReference]

    var body: some View {
        if photos.isEmpty { Text("No linked progress photos.").font(.caption).foregroundStyle(Palette.muted) }
        else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 105))], alignment: .leading, spacing: 8) {
                ForEach(photos) { photo in ProgressPhotoPreview(model: model, photo: photo, pixels: 420) }
            }
        }
    }
}

private struct ProgressPhotoPreview: View {
    private enum Problem { case ask, off, missing }
    private struct Load: Equatable { let location: PhotoLocation; let revision: Int; let active: Bool }

    let model: TrainingModel
    let photo: DevicePhotoReference
    let pixels: Int
    @EnvironmentObject private var access: ProgressPhotoAccess
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var image: UIImage?
    @State private var problem: Problem?
    @State private var choosing = false
    @State private var choice: PhotosPickerItem?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Linked progress photo")
                    .privacySensitive()
            } else {
                switch problem {
                case .ask: Button { Task { await ask() } } label: { tile("eye", "Show photo") }
                case .off:
                    Menu {
                        Button("Choose photo again", systemImage: "photo.on.rectangle") { choosing = true }
                        Button("Allow Photos access", systemImage: "gear") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    } label: { tile("eye.slash", "Show photo") }
                case .missing: Button { choosing = true } label: { tile("photo.on.rectangle", "Choose photo again") }
                case nil: ProgressView().accessibilityLabel("Loading photo")
                }
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 103, maxHeight: pixels > 500 ? 320 : 160)
        .background(Palette.soft, in: RoundedRectangle(cornerRadius: panelRadius))
        .photosPicker(isPresented: $choosing, selection: $choice, matching: .images, preferredItemEncoding: .current, photoLibrary: .shared())
        .onChange(of: choice) { Task { await replace() } }
        .task(id: Load(location: photo.location, revision: access.revision, active: scenePhase == .active)) {
            // Hidden while the app is in the background, so the app switcher never shows it.
            guard scenePhase == .active else { image = nil; return }
            await load()
        }
    }

    private func tile(_ icon: String, _ label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(label).font(.caption.weight(.medium)).multilineTextAlignment(.center)
        }
        .padding(7).foregroundStyle(Palette.purple)
        .frame(maxWidth: .infinity, minHeight: 103).contentShape(Rectangle())
    }

    private func ask() async {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        access.reload()
    }

    private func replace() async {
        guard let item = choice else { return }
        choice = nil
        guard let identifier = item.itemIdentifier else { return }
        image = nil
        problem = nil
        await item.keepCopy(in: model.photoCopies)
        _ = model.updateUserData { try $0.replaceProgressPhoto(photo.id, with: identifier) }
        access.reload()
    }

    private func load() async {
        let copies = model.photoCopies, location = photo.location, edge = pixels
        func saved() async -> UIImage? {
            await Task.detached {
                if case .appFile(let path) = location, location.isValid, let base = try? TrainingFiles.applicationSupport().directory {
                    return ProgressPhotoCopies.image(at: base.appendingPathComponent(path), longEdge: edge).map { UIImage(cgImage: $0) }
                }
                return copies?.image(for: location, longEdge: edge).map { UIImage(cgImage: $0) }
            }.value
        }
        var result = await saved(), found: Problem?
        if result == nil, case .photoLibrary(let identifier) = location {
            switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
            case .notDetermined: found = .ask
            case .authorized, .limited:
                // Photos linked before copies existed get one the first time they can be read.
                if let original = await original(identifier), model.records.photos.contains(where: { $0.location == location }) {
                    try? await Task.detached { try copies?.save(original, for: location) }.value
                    result = await saved()
                }
                if result == nil { found = .missing }
            case .denied: found = .off
            default: found = .missing
            }
        } else if result == nil { found = .missing }
        guard !Task.isCancelled else { return }
        image = result
        problem = found
    }

    private func original(_ identifier: String) async -> Data? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { done in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in done.resume(returning: data) }
        }
    }
}

private extension PhotosPickerItem {
    /// The picker hands over the photo itself, so this needs no Photos permission.
    func keepCopy(in copies: ProgressPhotoCopies?) async {
        guard let itemIdentifier, let copies, let original = try? await loadTransferable(type: Data.self) else { return }
        try? await Task.detached { try copies.save(original, for: .photoLibrary(localIdentifier: itemIdentifier)) }.value
    }
}

struct ProgressPhotosSheet: View {
    let model: TrainingModel
    let day: WorkoutDate
    var sessionID: UUID? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var access: ProgressPhotoAccess
    @State private var picker = false
    @State private var selection: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var busy = false
    @State private var notice: String?
    @State private var needsSettings = false
    @State private var pendingRemoval: DevicePhotoReference?

    private var links: [DevicePhotoReference] {
        model.records.progressPhotos(on: day).filter { photo in
            photo.subject == sessionID.map(PhotoSubject.session)
        }
    }

    var body: some View {
        NavigationStack {
            List { Group {
                Section(day.long) {
                    HStack {
                        Button("Choose device photos") { picker = true }.disabled(busy)
                        if busy { Spacer(); ProgressView() }
                    }
                    Button("Take photo") { Task { await prepareCamera() } }.disabled(busy)
                    if let notice { Text(notice).font(.caption).foregroundStyle(Palette.muted) }
                    if let error = model.storageError { Text(error).font(.caption).foregroundStyle(Palette.red) }
                    if !links.isEmpty {
                        ForEach(links) { photo in
                            VStack(alignment: .leading, spacing: 4) {
                                ProgressPhotoPreview(model: model, photo: photo, pixels: 540)
                                Button("Remove link", role: .destructive) { pendingRemoval = photo }
                                    .buttonStyle(.borderless)
                            }
                        }
                    } else { Text("No linked progress photos.").font(.caption) }
                }
                Section {
                    Text(photoPrivacy).font(.caption).foregroundStyle(Palette.muted)
                    if needsSettings {
                        Button("Open device settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }
            }.listRowBackground(Palette.surface) }
            .navigationTitle("Progress photos").navigationBarTitleDisplayMode(.inline).panelForm()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .photosPicker(isPresented: $picker, selection: $selection, maxSelectionCount: 8, matching: .images,
                preferredItemEncoding: .current, photoLibrary: .shared())
            .onChange(of: selection) { Task { await linkSelection() } }
            .fullScreenCover(isPresented: $camera) {
                ProgressPhotoCamera { picture in
                    camera = false
                    if let picture { Task { await saveCaptured(picture) } }
                }.ignoresSafeArea()
            }
            .confirmationDialog("Remove photo link?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
                Button("Remove link", role: .destructive) {
                    if let photo = pendingRemoval { _ = model.updateUserData { try $0.unlinkProgressPhoto(photo.id) } }
                }
            } message: { Text("The original stays in Photos.") }
        }
    }

    private func linkSelection() async {
        guard !selection.isEmpty else { return }
        let chosen = selection, identifiers = chosen.compactMap(\.itemIdentifier)
        selection = []
        needsSettings = false
        notice = identifiers.count < chosen.count ? "One or more items had no Photos reference. Save them to your Photos library and select them again." : nil
        guard !identifiers.isEmpty else { return }
        busy = true
        defer { busy = false }
        for item in chosen { await item.keepCopy(in: model.photoCopies) }
        _ = model.updateUserData { try $0.linkProgressPhotos(identifiers, on: day, sessionID: sessionID) }
        access.reload()
    }

    private func prepareCamera() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        notice = nil
        needsSettings = false
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            notice = "The camera is unavailable. You can still choose an existing photo."; return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed: Bool
        if status == .notDetermined { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        else { allowed = status == .authorized }
        guard allowed else {
            notice = status == .restricted ? "Camera access is restricted on this device." : "Camera access is off. You can still choose an existing photo."
            needsSettings = status != .restricted
            return
        }
        let added = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        let permission = added == .notDetermined ? await PHPhotoLibrary.requestAuthorization(for: .addOnly) : added
        guard permission == .authorized || permission == .limited else {
            notice = permission == .restricted ? "This device restricts additions to Photos." : "Allow Photos additions in Settings to save a new camera photo."
            needsSettings = permission != .restricted
            return
        }
        camera = true
    }

    private func saveCaptured(_ picture: UIImage) async {
        busy = true
        defer { busy = false }
        do {
            let identifier = try await saveToDevicePhotos(picture), copies = model.photoCopies
            try? await Task.detached {
                if let photo = picture.jpegData(compressionQuality: 0.95) { try copies?.save(photo, for: .photoLibrary(localIdentifier: identifier)) }
            }.value
            if !model.updateUserData({ try $0.linkProgressPhotos([identifier], on: day, sessionID: sessionID) }) {
                notice = "The photo was saved in Photos. Choose it again to retry linking."
            }
            access.reload()
        } catch {
            notice = "The camera photo could not be saved to Photos."
        }
    }
}

private struct ProgressPhotoCamera: UIViewControllerRepresentable {
    let finished: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) { controller.sourceType = .camera }
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finished: (UIImage?) -> Void
        init(finished: @escaping (UIImage?) -> Void) { self.finished = finished }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finished(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finished(info[.originalImage] as? UIImage)
        }
    }
}

private final class CreatedPhotoIdentifier: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    func set(_ id: String?) { lock.lock(); defer { lock.unlock() }; value = id }
    func get() -> String? { lock.lock(); defer { lock.unlock() }; return value }
}

private func saveToDevicePhotos(_ image: UIImage) async throws -> String {
    let identifier = CreatedPhotoIdentifier()
    return try await withCheckedThrowingContinuation { continuation in
        PHPhotoLibrary.shared().performChanges({
            identifier.set(PHAssetChangeRequest.creationRequestForAsset(from: image).placeholderForCreatedAsset?.localIdentifier)
        }, completionHandler: { saved, error in
            if saved, let id = identifier.get() { continuation.resume(returning: id) }
            else { continuation.resume(throwing: error ?? TrainingDataError.invalidRecord("The photo could not be saved.")) }
        })
    }
}

struct ProgressPhotoComparisonSheet: View {
    let model: TrainingModel
    @Environment(\.dismiss) private var dismiss
    @State private var left: Date
    @State private var right: Date

    init(model: TrainingModel, selected: WorkoutDate) {
        self.model = model
        let dates = model.records.progressPhotoDates
        let newer = dates.contains(selected) ? selected : (dates.last ?? selected)
        _right = State(initialValue: newer.localPickerDate)
        _left = State(initialValue: (dates.last { $0 < newer } ?? dates.first { $0 != newer } ?? newer.offset(-7)).localPickerDate)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    DatePicker("First date", selection: $left, displayedComponents: .date)
                    DatePicker("Second date", selection: $right, displayedComponents: .date)
                    let a = WorkoutDate(left), b = WorkoutDate(right)
                    if a == b {
                        Text("Choose two different dates to compare.").font(.subheadline)
                    } else {
                        HStack(alignment: .top, spacing: 8) {
                            PhotoComparisonColumn(model: model, day: a, photos: model.records.progressPhotos(on: a)).id(a)
                            PhotoComparisonColumn(model: model, day: b, photos: model.records.progressPhotos(on: b)).id(b)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Text(photoPrivacy).font(.caption).foregroundStyle(Palette.muted)
                }.padding(14)
            }
            .navigationTitle("Compare progress photos").navigationBarTitleDisplayMode(.inline).background(Palette.background).font(.body).tint(Palette.accent)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

private struct PhotoComparisonColumn: View {
    let model: TrainingModel
    let day: WorkoutDate
    let photos: [DevicePhotoReference]
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(day.formatted(.dateTime.month(.abbreviated).day().year())).font(.subheadline.weight(.medium))
            if let photo = photos.first(where: { $0.id == selection }) ?? photos.first {
                if photos.count > 1 {
                    Picker("Photo for \(day.key)", selection: Binding(get: { photo.id }, set: { selection = $0 })) {
                        ForEach(photos.indices, id: \.self) { index in
                            Text("Photo \(index + 1)").tag(photos[index].id)
                        }
                    }
                }
                ProgressPhotoPreview(model: model, photo: photo, pixels: 850)
            } else {
                Text("No linked photos").font(.caption).foregroundStyle(Palette.muted)
            }
        }.panel(10)
    }
}
