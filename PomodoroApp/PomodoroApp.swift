import SwiftUI
import AppKit

// MARK: - Configuración

enum Config {
    static let focusSeconds: TimeInterval = 25 * 60   // Para probar rápido, pon 10
    static let breakSeconds: TimeInterval = 5 * 60

    // Deben llamarse exactamente igual que tus atajos en la app Atajos
    static let dndOnShortcut = "PomodoroOn"
    static let dndOffShortcut = "PomodoroOff"
}

// MARK: - Lógica (equivale a un store)

@MainActor
@Observable
final class PomodoroTimer {
    enum Phase { case focus, rest }

    private(set) var phase: Phase = .focus
    private(set) var remaining: TimeInterval = Config.focusSeconds
    private(set) var isRunning = false

    private var endDate: Date?
    private var ticker: Task<Void, Never>?
    private var dndActive = false

    var timeText: String {
        let total = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var phaseText: String {
        phase == .focus ? "Concentración" : "Descanso"
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        // Se guarda la hora de fin, así no se desfasa si la Mac duerme
        endDate = Date().addingTimeInterval(remaining)
        if phase == .focus { setDND(true) }

        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func pause() {
        guard isRunning else { return }
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        stopTicking()
        setDND(false)
    }

    func reset() {
        stopTicking()
        setDND(false)
        phase = .focus
        remaining = Config.focusSeconds
    }

    func quit() {
        stopTicking()
        guard dndActive else {
            NSApp.terminate(nil)
            return
        }
        // Desactiva No molestar antes de cerrar
        setDND(false)
        Task {
            try? await Task.sleep(for: .seconds(1))
            NSApp.terminate(nil)
        }
    }

    private func tick() {
        guard isRunning, let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining == 0 { finishPhase() }
    }

    private func finishPhase() {
        stopTicking()
        setDND(false)
        NSSound(named: "Glass")?.play()

        // Deja lista la siguiente fase; el usuario presiona Iniciar
        phase = phase == .focus ? .rest : .focus
        remaining = phase == .focus ? Config.focusSeconds : Config.breakSeconds
    }

    private func stopTicking() {
        ticker?.cancel()
        ticker = nil
        endDate = nil
        isRunning = false
    }

    // MARK: No molestar, mediante la app Atajos

    private func setDND(_ on: Bool) {
        guard on != dndActive else { return }
        dndActive = on

        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [
            URLQueryItem(name: "name", value: on ? Config.dndOnShortcut : Config.dndOffShortcut)
        ]
        guard let url = components.url else { return }

        let options = NSWorkspace.OpenConfiguration()
        options.activates = false   // Intenta no traer Atajos al frente
        NSWorkspace.shared.open(url, configuration: options, completionHandler: nil)
    }
}

// MARK: - Interfaz (equivale a un componente)

struct PomodoroView: View {
    let timer: PomodoroTimer

    var body: some View {
        VStack(spacing: 16) {
            Text(timer.phaseText)
                .font(.headline)
                .foregroundStyle(.secondary)

            Text(timer.timeText)
                .font(.system(size: 48, weight: .semibold, design: .rounded))
                .monospacedDigit()

            HStack {
                Button(timer.isRunning ? "Pausar" : "Iniciar") {
                    if timer.isRunning { timer.pause() } else { timer.start() }
                }
                .buttonStyle(.borderedProminent)

                Button("Reiniciar") { timer.reset() }
            }

            Divider()

            Button("Salir") { timer.quit() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 240)
    }
}

// MARK: - Punto de entrada

@main
struct PomodoroApp: App {
    @State private var timer = PomodoroTimer()

    var body: some Scene {
        MenuBarExtra {
            PomodoroView(timer: timer)
        } label: {
            Text(timer.timeText)
                .monospacedDigit()
        }
        .menuBarExtraStyle(.window)
    }
}
