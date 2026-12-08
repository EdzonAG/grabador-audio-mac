import Foundation
import AVFoundation

/// Escribe audio a un .m4a (AAC mono). Convierte el formato de entrada si hace falta
/// y rellena con silencio los huecos (p. ej. mientras la app aún no suena o al
/// reconectar audífonos) para que la línea de tiempo coincida con el reloj real.
final class AudioFileWriter {
    let url: URL
    private var file: AVAudioFile?
    private let format: AVAudioFormat
    private let queue: DispatchQueue
    private var converter: AVAudioConverter?
    private var converterInput: AVAudioFormat?
    private let startUptime = ProcessInfo.processInfo.systemUptime
    private var framesWritten: AVAudioFramePosition = 0

    private var peakSinceReport: Float = 0
    private var lastReport: TimeInterval = 0
    var levelHandler: ((Float) -> Void)?

    init(url: URL, sampleRate: Double = 48_000, bitRate: Int = 64_000, label: String) throws {
        self.url = url
        self.queue = DispatchQueue(label: "writer.\(label)", qos: .userInitiated)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: bitRate,
        ]
        let f = try AVAudioFile(forWriting: url, settings: settings,
                                commonFormat: .pcmFormatFloat32, interleaved: false)
        file = f
        format = f.processingFormat
    }

    func enqueue(_ buffer: AVAudioPCMBuffer) {
        queue.async { self.write(buffer) }
    }

    func close() {
        queue.sync {
            if #available(macOS 15.0, *) { file?.close() }
            file = nil
        }
    }

    private func write(_ input: AVAudioPCMBuffer) {
        guard let file, input.frameLength > 0, let buffer = convert(input) , buffer.frameLength > 0 else { return }
        padSilenceIfNeeded(incoming: buffer.frameLength, file: file)
        do {
            try file.write(from: buffer)
            framesWritten += AVAudioFramePosition(buffer.frameLength)
        } catch {
            NSLog("Error al escribir audio: \(error)")
        }
        reportLevel(buffer)
    }

    private func convert(_ input: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if input.format == format { return input }
        if converterInput != input.format {
            converter = AVAudioConverter(from: input.format, to: format)
            converter?.downmix = true
            converterInput = input.format
        }
        guard let converter else { return nil }
        let ratio = format.sampleRate / input.format.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return input
        }
        if let error { NSLog("Error de conversión: \(error)"); return nil }
        return out
    }

    private func padSilenceIfNeeded(incoming: AVAudioFrameCount, file: AVAudioFile) {
        let rate = format.sampleRate
        let elapsed = ProcessInfo.processInfo.systemUptime - startUptime
        let expected = AVAudioFramePosition(elapsed * rate) - AVAudioFramePosition(incoming)
        var gap = expected - framesWritten
        guard gap > AVAudioFramePosition(rate * 0.2) else { return }
        let chunk = AVAudioFrameCount(rate)
        guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
        while gap > 0 {
            let n = AVAudioFrameCount(min(AVAudioFramePosition(chunk), gap))
            silence.frameLength = n
            if let ch = silence.floatChannelData { memset(ch[0], 0, Int(n) * MemoryLayout<Float>.size) }
            do { try file.write(from: silence) } catch { return }
            framesWritten += AVAudioFramePosition(n)
            gap -= AVAudioFramePosition(n)
        }
    }

    private func reportLevel(_ buffer: AVAudioPCMBuffer) {
        guard let ch = buffer.floatChannelData else { return }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += ch[0][i] * ch[0][i] }
        let rms = sqrt(sum / Float(max(n, 1)))
        peakSinceReport = max(peakSinceReport, rms)
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastReport >= 0.1 {
            let db = 20 * log10(max(peakSinceReport, 1e-6))
            levelHandler?(max(0, min(1, (db + 60) / 60)))
            peakSinceReport = 0
            lastReport = now
        }
    }
}
