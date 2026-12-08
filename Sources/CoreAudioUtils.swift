import Foundation
import CoreAudio
import AVFoundation

struct CoreAudioError: LocalizedError {
    let status: OSStatus
    let what: String
    var errorDescription: String? { "\(what) (OSStatus \(status))" }
}

enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func check(_ status: OSStatus, _ what: String) throws {
        guard status == noErr else { throw CoreAudioError(status: status, what: what) }
    }

    static func get<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) throws -> T {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        var value = initial
        let status = withUnsafeMutablePointer(to: &value) { ptr in
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, ptr)
        }
        try check(status, "No se pudo leer la propiedad de audio")
        return value
    }

    static func getObjectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> [AudioObjectID] {
        var addr = address(selector)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size), "No se pudo leer la lista de objetos")
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: count)
        try check(AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &list), "No se pudo leer la lista de objetos")
        return list
    }

    static func getString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>? = nil
        let status = withUnsafeMutablePointer(to: &value) { ptr in
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, ptr)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

/// Un proceso que tiene (o tuvo) un cliente de audio abierto en Core Audio.
struct AudioProcessInfo {
    let objectID: AudioObjectID
    let pid: pid_t
    let bundleID: String
    let path: String
    let isPlaying: Bool

    static func all() -> [AudioProcessInfo] {
        guard let ids = try? CA.getObjectList(CA.system, kAudioHardwarePropertyProcessObjectList) else { return [] }
        return ids.compactMap { id in
            guard let pid = try? CA.get(id, kAudioProcessPropertyPID, pid_t(-1)), pid > 0 else { return nil }
            let bundle = CA.getString(id, kAudioProcessPropertyBundleID) ?? ""
            let running = (try? CA.get(id, kAudioProcessPropertyIsRunningOutput, UInt32(0))) ?? 0
            return AudioProcessInfo(objectID: id, pid: pid, bundleID: bundle,
                                    path: executablePath(pid), isPlaying: running != 0)
        }
    }

    static func executablePath(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return "" }
        return String(cString: buffer)
    }
}

/// La app que se quiere grabar. Se identifica por bundle ID y por la ruta del .app,
/// así también se capturan sus procesos auxiliares (helpers / renderers / WebViews).
struct AppTarget: Identifiable, Hashable, Codable {
    var id: String { bundleID }
    let name: String
    let bundleID: String
    let bundlePath: String
    var isRunning: Bool = true
    var isPlaying: Bool = false

    func matches(_ p: AudioProcessInfo) -> Bool {
        if p.pid == getpid() { return false }
        if !bundlePath.isEmpty, p.path.hasPrefix(bundlePath + "/") { return true }
        if !bundleID.isEmpty, p.bundleID == bundleID || p.bundleID.hasPrefix(bundleID + ".") { return true }
        return false
    }
}

extension AVAudioPCMBuffer {
    /// Copia profunda: los buffers de Core Audio solo son válidos durante el callback.
    func deepCopy() -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(frameLength, 1)) else { return nil }
        copy.frameLength = frameLength
        let src = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBufferList))
        let dst = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for i in 0..<min(src.count, dst.count) {
            guard let s = src[i].mData, let d = dst[i].mData else { continue }
            let bytes = min(src[i].mDataByteSize, dst[i].mDataByteSize)
            memcpy(d, s, Int(bytes))
            dst[i].mDataByteSize = bytes
        }
        return copy
    }
}
