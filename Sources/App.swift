import SwiftUI
import AppKit

@main
struct GrabadorAudioApp: App {
    @StateObject private var controller = RecorderController()

    var body: some Scene {
        MenuBarExtra {
            ContentView().environmentObject(controller)
        } label: {
            MenuBarLabel(controller: controller)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var controller: RecorderController
    var body: some View {
        if controller.isRecording {
            HStack(spacing: 4) {
                Image(systemName: "record.circle.fill")
                Text(RecorderController.format(controller.elapsed)).monospacedDigit()
            }
        } else {
            Image(systemName: "waveform.circle")
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var c: RecorderController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "waveform.circle.fill").font(.title2).foregroundStyle(.tint)
                Text("Grabador de audio por app").font(.headline)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Grabar solo el audio de:").font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Picker("", selection: $c.selectedID) {
                        ForEach(c.apps) { app in
                            Text(label(for: app)).tag(app.id)
                        }
                    }
                    .labelsHidden()
                    .disabled(c.isRecording || c.isFinishing)
                    Button { c.refreshApps() } label: { Image(systemName: "arrow.clockwise") }
                        .help("Actualizar lista de apps")
                        .disabled(c.isRecording)
                }
            }

            Toggle("Incluir mi micrófono (mi voz)", isOn: $c.includeMic)
                .disabled(c.isRecording || c.isFinishing)

            Button(action: c.toggle) {
                HStack {
                    Image(systemName: c.isRecording ? "stop.fill" : "record.circle")
                    Text(c.isRecording ? "Detener" : (c.isFinishing ? "Guardando…" : "Grabar"))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(c.isRecording ? .red : .accentColor)
            .controlSize(.large)
            .disabled(c.isFinishing || c.selectedTarget == nil)
            .keyboardShortcut(.defaultAction)

            if c.isRecording {
                VStack(alignment: .leading, spacing: 6) {
                    Text(RecorderController.format(c.elapsed))
                        .font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                    LevelBar(title: c.selectedTarget?.name ?? "App", level: c.appLevel)
                    if c.includeMic { LevelBar(title: "Micrófono", level: c.micLevel) }
                }
            }

            Text(c.status).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let last = c.lastRecording, !c.isRecording {
                Button { c.revealLast() } label: {
                    Label(last.lastPathComponent, systemImage: "doc.richtext")
                        .lineLimit(1).truncationMode(.middle)
                }
                .buttonStyle(.link)
            }

            Divider()
            HStack {
                Button("Abrir carpeta") { c.openFolder() }
                Spacer()
                Button("Salir") { c.quit() }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { if !c.isRecording { c.refreshApps() } }
    }

    private func label(for app: AppTarget) -> String {
        var s = app.name
        if app.isPlaying { s = "🔊 " + s }
        if !app.isRunning { s += " (cerrada)" }
        return s
    }
}

struct LevelBar: View {
    let title: String
    let level: Float
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.caption).frame(width: 80, alignment: .leading).lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(level > 0.85 ? Color.orange : Color.green)
                        .frame(width: geo.size.width * CGFloat(level))
                        .animation(.linear(duration: 0.1), value: level)
                }
            }
            .frame(height: 6)
        }
    }
}
