import Foundation
import AVFoundation

/// Graba el micrófono predeterminado (tu voz) en su propio archivo.
final class MicRecorder {
    private let engine = AVAudioEngine()
    private let writer: AudioFileWriter

    init(writer: AudioFileWriter) { self.writer = writer }

    func start() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw CoreAudioError(status: -1, what: "No hay micrófono disponible")
        }
        let writer = self.writer
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            if let copy = buffer.deepCopy() { writer.enqueue(copy) }
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    static func ensurePermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }
}

/// Mezcla varias pistas de audio (app + micrófono) en un solo .m4a.
enum AudioMixer {
    static func mix(_ inputs: [URL], to output: URL) async throws {
        let composition = AVMutableComposition()
        for url in inputs {
            let asset = AVURLAsset(url: url)
            guard let track = try await asset.loadTracks(withMediaType: .audio).first else { continue }
            let duration = try await asset.load(.duration)
            guard let dest = composition.addMutableTrack(withMediaType: .audio,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try dest.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: track, at: .zero)
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw CoreAudioError(status: -1, what: "No se pudo preparar la mezcla")
        }
        try? FileManager.default.removeItem(at: output)
        if #available(macOS 15.0, *) {
            try await export.export(to: output, as: .m4a)
        } else {
            export.outputURL = output
            export.outputFileType = .m4a
            await export.export()
            if let error = export.error { throw error }
        }
    }
}
