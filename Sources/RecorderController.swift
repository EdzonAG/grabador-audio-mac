import Foundation
import AppKit
import AVFoundation

@MainActor
final class RecorderController: ObservableObject {
    @Published var apps: [AppTarget] = []
    @Published var selectedID: String = "" { didSet { saveSelection() } }
    @Published var includeMic: Bool = UserDefaults.standard.object(forKey: "includeMic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(includeMic, forKey: "includeMic") }
    }
    @Published private(set) var isRecording = false
    @Published private(set) var isFinishing = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var appLevel: Float = 0
    @Published private(set) var micLevel: Float = 0
    @Published private(set) var status = "Listo para grabar"
    @Published private(set) var lastRecording: URL?

    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Grabaciones de Reuniones", isDirectory: true)

    private var tap: ProcessTapRecorder?
    private var mic: MicRecorder?
    private var appWriter: AudioFileWriter?
    private var micWriter: AudioFileWriter?
    private var finalURL: URL?
    private var timer: Timer?
    private var startDate = Date()

    init() {
        if let data = UserDefaults.standard.data(forKey: "selectedApp"),
           let saved = try? JSONDecoder().decode(AppTarget.self, from: data) {
            selectedID = saved.id
        }
        refreshApps()
    }

    var selectedTarget: AppTarget? { apps.first { $0.id == selectedID } }

    // MARK: - Lista de apps

    func refreshApps() {
        let audio = AudioProcessInfo.all()
        var list: [AppTarget] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,
                  app.processIdentifier != getpid(),
                  let id = app.bundleIdentifier, let url = app.bundleURL else { return nil }
            var t = AppTarget(name: app.localizedName ?? url.deletingPathExtension().lastPathComponent,
                              bundleID: id, bundlePath: url.path)
            t.isPlaying = audio.contains { t.matches($0) && $0.isPlaying }
            return t
        }
        // Mantener la app guardada aunque no esté abierta (p. ej. Teams aún cerrado).
        if let data = UserDefaults.standard.data(forKey: "selectedApp"),
           var saved = try? JSONDecoder().decode(AppTarget.self, from: data),
           !list.contains(where: { $0.id == saved.id }) {
            saved.isRunning = false
            saved.isPlaying = false
            list.append(saved)
        }
        list.sort { ($0.isPlaying ? 0 : 1, $0.name.lowercased()) < ($1.isPlaying ? 0 : 1, $1.name.lowercased()) }
        apps = list

        if selectedTarget == nil {
            selectedID = list.first { $0.bundleID.lowercased().contains("teams") }?.id
                ?? list.first { $0.isPlaying }?.id
                ?? list.first?.id ?? ""
        }
    }

    private func saveSelection() {
        guard let t = apps.first(where: { $0.id == selectedID }),
              let data = try? JSONEncoder().encode(t) else { return }
        UserDefaults.standard.set(data, forKey: "selectedApp")
    }

    // MARK: - Grabar / detener

    func toggle() {
        if isRecording { Task { await stop() } } else { Task { await start() } }
    }

    func start() async {
        guard !isRecording, !isFinishing, let target = selectedTarget else { return }
        var useMic = includeMic
        if useMic, !(await MicRecorder.ensurePermission()) {
            useMic = false
            status = "Sin permiso de micrófono: solo se grabará la app"
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = Self.stampFormatter.string(from: Date())
            let base = "\(stamp) - \(target.name)"
            let final = folder.appendingPathComponent("\(base).m4a")
            let appURL = useMic ? folder.appendingPathComponent("\(base) (app).m4a") : final

            let appWriter = try AudioFileWriter(url: appURL, label: "app")
            appWriter.levelHandler = { [weak self] l in Task { @MainActor in self?.appLevel = l } }
            let tap = ProcessTapRecorder(target: target, writer: appWriter)
            tap.onStatus = { [weak self] s in Task { @MainActor in self?.status = s } }

            if useMic {
                let micWriter = try AudioFileWriter(url: folder.appendingPathComponent("\(base) (mic).m4a"), label: "mic")
                micWriter.levelHandler = { [weak self] l in Task { @MainActor in self?.micLevel = l } }
                let mic = MicRecorder(writer: micWriter)
                do {
                    try mic.start()
                    self.mic = mic
                    self.micWriter = micWriter
                } catch {
                    micWriter.close()
                    try? FileManager.default.removeItem(at: micWriter.url)
                    status = "No se pudo usar el micrófono: \(error.localizedDescription)"
                }
            }
            tap.start()

            self.tap = tap
            self.appWriter = appWriter
            self.finalURL = final
            startDate = Date()
            elapsed = 0
            isRecording = true
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.elapsed = Date().timeIntervalSince(self.startDate)
                }
            }
        } catch {
            status = "Error: \(error.localizedDescription)"
        }
    }

    func stop() async {
        guard isRecording else { return }
        timer?.invalidate(); timer = nil
        isRecording = false
        isFinishing = true
        defer { isFinishing = false; appLevel = 0; micLevel = 0 }

        tap?.stop(); tap = nil
        mic?.stop(); mic = nil
        appWriter?.close()
        micWriter?.close()

        guard let final = finalURL, let appURL = appWriter?.url else { return }
        if let micURL = micWriter?.url {
            status = "Mezclando tu voz con el audio de la app…"
            do {
                try await AudioMixer.mix([appURL, micURL], to: final)
                try? FileManager.default.removeItem(at: appURL)
                try? FileManager.default.removeItem(at: micURL)
                lastRecording = final
                status = "Guardado: \(final.lastPathComponent)"
            } catch {
                lastRecording = appURL
                status = "No se pudo mezclar; se guardaron las pistas por separado"
            }
        } else {
            lastRecording = final
            status = "Guardado: \(final.lastPathComponent)"
        }
        appWriter = nil
        micWriter = nil
        finalURL = nil
    }

    func quit() {
        Task {
            await stop()
            NSApp.terminate(nil)
        }
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    func revealLast() {
        guard let url = lastRecording else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm"
        return f
    }()

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}
