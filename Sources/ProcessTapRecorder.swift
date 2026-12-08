import Foundation
import CoreAudio
import AVFoundation

/// Captura solo el audio que reproducen los procesos de una app, usando los
/// Core Audio Process Taps de macOS (14.4+). No graba video ni el resto del sistema.
/// Si la app abre nuevos procesos de audio o cambias de bocinas/audífonos,
/// el tap se reconstruye automáticamente y la grabación continúa en el mismo archivo.
final class ProcessTapRecorder {
    let target: AppTarget
    private let writer: AudioFileWriter
    var onStatus: ((String) -> Void)?

    private let control = DispatchQueue(label: "tap.control")
    private let ioQueue = DispatchQueue(label: "tap.io", qos: .userInteractive)

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var tapped: Set<AudioObjectID> = []
    private var running = false
    private var pendingRebuild: DispatchWorkItem?

    private var processListBlock: AudioObjectPropertyListenerBlock?
    private var outputDeviceBlock: AudioObjectPropertyListenerBlock?

    init(target: AppTarget, writer: AudioFileWriter) {
        self.target = target
        self.writer = writer
    }

    func start() {
        control.sync {
            running = true
            installListeners()
            rebuild(force: true)
        }
    }

    func stop() {
        control.sync {
            running = false
            pendingRebuild?.cancel()
            removeListeners()
            teardown()
        }
    }

    // MARK: - Construcción del tap

    private func matchingProcesses() -> [AudioObjectID] {
        AudioProcessInfo.all().filter { target.matches($0) }.map(\.objectID)
    }

    private func rebuild(force: Bool) {
        guard running else { return }
        let ids = matchingProcesses()
        let set = Set(ids)

        if set.isEmpty {
            if procID != nil { teardown() }
            tapped = []
            status("Esperando audio de \(target.name)… (se grabará en cuanto suene)")
            return
        }
        // Si solo desaparecieron procesos, el tap actual sigue sirviendo.
        if !force, procID != nil, set.isSubset(of: tapped) { return }

        teardown()
        do {
            try build(ids)
            tapped = set
            status("Grabando audio de \(target.name)")
        } catch {
            teardown()
            status("Error al capturar: \(error.localizedDescription)")
        }
    }

    private func build(_ processes: [AudioObjectID]) throws {
        let description = CATapDescription(monoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Grabador de Audio"
        description.muteBehavior = .unmuted   // tú sigues escuchando normal
        description.isPrivate = true

        var newTap = AudioObjectID(kAudioObjectUnknown)
        try CA.check(AudioHardwareCreateProcessTap(description, &newTap),
                     "No se pudo crear el tap (¿diste permiso de 'Grabación de audio del sistema'?)")
        tapID = newTap

        let outputDevice = try CA.get(CA.system, kAudioHardwarePropertyDefaultOutputDevice, AudioDeviceID(0))
        guard let outputUID = CA.getString(outputDevice, kAudioDevicePropertyDeviceUID) else {
            throw CoreAudioError(status: -1, what: "No se encontró el dispositivo de salida")
        }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "GrabadorAudio-Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        var newAggregate = AudioObjectID(kAudioObjectUnknown)
        try CA.check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &newAggregate),
                     "No se pudo crear el dispositivo agregado")
        aggregateID = newAggregate

        var asbd = try CA.get(tapID, kAudioTapPropertyFormat, AudioStreamBasicDescription())
        // El dispositivo agregado entrega muestras a la frecuencia real de la salida
        // (p. ej. 96 kHz en las bocinas de la MacBook), que puede no coincidir con la del tap.
        if let deviceRate = try? CA.get(aggregateID, kAudioDevicePropertyNominalSampleRate, Float64(0)), deviceRate > 0 {
            asbd.mSampleRate = deviceRate
        }
        guard let tapFormat = AVAudioFormat(streamDescription: &asbd) else {
            throw CoreAudioError(status: -1, what: "Formato de audio del tap no soportado")
        }

        let writer = self.writer
        var newProc: AudioDeviceIOProcID?
        try CA.check(AudioDeviceCreateIOProcIDWithBlock(&newProc, aggregateID, ioQueue) { _, inInput, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: tapFormat, bufferListNoCopy: inInput, deallocator: nil),
                  let copy = buffer.deepCopy() else { return }
            writer.enqueue(copy)
        }, "No se pudo crear el callback de audio")
        procID = newProc

        try CA.check(AudioDeviceStart(aggregateID, procID), "No se pudo iniciar la captura")
    }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    // MARK: - Escuchar cambios del sistema

    private func scheduleRebuild(force: Bool) {
        pendingRebuild?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.rebuild(force: force) }
        pendingRebuild = item
        control.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    private func installListeners() {
        let processBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.scheduleRebuild(force: false)
        }
        let deviceBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.scheduleRebuild(force: true)
        }
        var a1 = CA.address(kAudioHardwarePropertyProcessObjectList)
        var a2 = CA.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(CA.system, &a1, control, processBlock)
        AudioObjectAddPropertyListenerBlock(CA.system, &a2, control, deviceBlock)
        processListBlock = processBlock
        outputDeviceBlock = deviceBlock
    }

    private func removeListeners() {
        if let b = processListBlock {
            var a = CA.address(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListenerBlock(CA.system, &a, control, b)
        }
        if let b = outputDeviceBlock {
            var a = CA.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectRemovePropertyListenerBlock(CA.system, &a, control, b)
        }
        processListBlock = nil
        outputDeviceBlock = nil
    }

    private func status(_ text: String) {
        onStatus?(text)
    }
}
