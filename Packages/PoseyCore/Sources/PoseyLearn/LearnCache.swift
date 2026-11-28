// PoseyLearn: owned by the Learn lane.
// Disk cache of learned dances: <Caches>/PoseyLearn/<key>.json (timeline) and <key>.masks (all masks, one file).
import Foundation
import PoseyCore

enum LearnCache {
    static let version = 1

    static var directory: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("PoseyLearn", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// File size plus an FNV-1a hash of the first and last 64 KB. Cheap, synchronous, and survives the file being
    /// copied to a new temporary URL (as Photos pickers do).
    static func key(for url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 0 else { return nil }
        let chunk: UInt64 = 64 * 1024
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ d: Data?) { for b in d ?? Data() { hash = (hash ^ UInt64(b)) &* 0x100_0000_01b3 } }
        try? handle.seek(toOffset: 0); mix(try? handle.read(upToCount: Int(chunk)))
        try? handle.seek(toOffset: size > chunk ? size - chunk : 0); mix(try? handle.read(upToCount: Int(chunk)))
        return "v\(version)-\(size)-\(String(hash, radix: 16))"
    }

    static func store(_ dance: LearnedDance) {
        guard let sil = dance.silhouette, let dir = directory, let key = key(for: dance.videoURL) else { return }
        guard let json = try? JSONEncoder().encode(dance.timeline) else { return }
        var blob = Data()
        for v in [sil.width, sil.height, sil.frames.count] { withUnsafeBytes(of: Int64(v).littleEndian) { blob.append(contentsOf: $0) } }
        withUnsafeBytes(of: sil.frameRate.bitPattern.littleEndian) { blob.append(contentsOf: $0) }
        blob.reserveCapacity(blob.count + sil.width * sil.height * sil.frames.count)
        for f in sil.frames { blob.append(f) }
        // Masks first, timeline last: the timeline's presence marks a complete entry.
        try? blob.write(to: dir.appendingPathComponent("\(key).masks"), options: .atomic)
        try? json.write(to: dir.appendingPathComponent("\(key).json"), options: .atomic)
    }

    static func load(_ url: URL) -> LearnedDance? {
        guard let dir = directory, let key = key(for: url),
              let json = try? Data(contentsOf: dir.appendingPathComponent("\(key).json")),
              let timeline = try? JSONDecoder().decode(PoseTimeline.self, from: json),
              let blob = try? Data(contentsOf: dir.appendingPathComponent("\(key).masks")), blob.count >= 32
        else { return nil }
        func int(_ i: Int) -> Int { Int(Int64(littleEndian: blob.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i * 8, as: Int64.self) })) }
        let w = int(0), h = int(1), n = int(2)
        let fps = Double(bitPattern: UInt64(littleEndian: blob.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 24, as: UInt64.self) }))
        let size = w * h
        guard w > 0, h > 0, n == timeline.frames.count, blob.count == 32 + size * n else { return nil }
        let frames = (0..<n).map { i in blob.subdata(in: (32 + i * size)..<(32 + (i + 1) * size)) }
        return LearnedDance(videoURL: url, timeline: timeline,
                            silhouette: SilhouetteMasks(width: w, height: h, frameRate: fps, frames: frames))
    }
}
