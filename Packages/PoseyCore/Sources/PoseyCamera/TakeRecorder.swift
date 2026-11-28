#if canImport(UIKit)
import Combine
import Foundation
import Photos
import ReplayKit
import UIKit

public enum TakeRecorderError: LocalizedError {
    case unavailable
    case alreadyRecording
    case notRecording
    case photosDenied

    public var errorDescription: String? {
        switch self {
        case .unavailable: return "Screen recording isn't available right now."
        case .alreadyRecording: return "Already recording."
        case .notRecording: return "Nothing is being recorded."
        case .photosDenied: return "Posey can't save to Photos. Allow it in Settings."
        }
    }
}

/// Records the app's own screen (camera, silhouette, score and all) with app audio, via ReplayKit.
@MainActor public final class TakeRecorder: ObservableObject {
    @Published public private(set) var isRecording = false
    private var busy = false

    public init() {}

    public func start() async throws {
        guard !isRecording, !busy else { throw TakeRecorderError.alreadyRecording }
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable else { throw TakeRecorderError.unavailable }
        busy = true
        defer { busy = false }
        recorder.isMicrophoneEnabled = false
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            recorder.startRecording { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
        isRecording = true
    }

    /// Stops and returns the movie file URL.
    public func stop() async throws -> URL {
        guard isRecording, !busy else { throw TakeRecorderError.notRecording }
        busy = true
        defer { busy = false }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("posey-take-\(UUID().uuidString)")
            .appendingPathExtension("mp4")
        let recorder = RPScreenRecorder.shared()
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                recorder.stopRecording(withOutput: url) { error in
                    if let error { cont.resume(throwing: error) } else { cont.resume() }
                }
            }
        } catch {
            isRecording = recorder.isRecording
            throw error
        }
        isRecording = false
        return url
    }

    /// Saves a movie to Photos (add-only permission).
    public static func saveToPhotos(_ url: URL) async throws {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard status == .authorized || status == .limited else { throw TakeRecorderError.photosDenied }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
#endif
