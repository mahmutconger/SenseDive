import AppKit
import SenseDiveCore

/// Does what Claude asks for in the window in front, one step at a time and only after the user agreed.
@MainActor
final class WindowSteps: ObservableObject {
    /// What the user decides about. Its label comes from the window, not from Claude.
    struct Request: Identifiable {
        let id = UUID()
        let step: WindowStep
        let control: WindowControl
        let app: String
        let title: String
    }
    enum Result {
        /// What Claude gets to know.
        case went(String), failed(String)
        case refused
    }
    @Published private(set) var request: Request?
    /// Whether steps are still allowed in this app.
    var isInFront: (NSRunningApplication) -> Bool = { _ in false }
    /// The user may have closed the panel, but must see what is asked.
    var showPanel: () -> Void = {}
    /// A text of the window goes to Claude.
    var sent: (WindowText) -> Void = { _ in }
    private var decision: CheckedContinuation<Bool, Never>?
    private var app: NSRunningApplication?
    private var reading: FrontWindow.Reading?
    private var nextNumber = 1

    /// Reads the window for a new question. It only has controls if Claude may use them.
    func begin(in app: NSRunningApplication, acts: Bool) async -> WindowText? {
        self.app = app
        nextNumber = 1
        return await read(acts: acts, limit: WindowText.limit)
    }
    private func read(acts: Bool, menu: FrontWindow.Menu? = nil, limit: Int) async -> WindowText? {
        reading = nil
        guard let app, let new = await FrontWindow.read(app, controlsFrom: acts ? nextNumber : nil, menu: menu, limit: limit) else { return nil }
        nextNumber = ((new.text.controls + new.text.items).last?.id ?? nextNumber - 1) + 1
        reading = new
        return new.text
    }
    func take(_ call: ToolCall) async -> Result {
        guard let step = WindowStep(call) else { return .failed("Nothing was done. The input does not follow the definition of the tool.") }
        guard let app, let reading, let control = reading.text.control(step.control), step.fits(control) else {
            return .failed("Nothing was done. The newest list has no such control for this tool.")
        }
        guard await agrees(to: Request(step: step, control: control, app: reading.text.app, title: reading.text.title)) else { return .refused }
        guard isInFront(app) else { return .failed("Nothing was done, because the user went to another app or turned steps off. End here and say so.") }
        let outcome = await FrontWindow.perform(step, in: app, reading)
        // The user did not ask about that window, so its text stays here.
        if case .elsewhere = outcome { return .failed("Nothing was done, because another window is in front now. End here and say so.") }
        // The window needs a moment to show the result.
        var menu: FrontWindow.Menu?
        switch outcome {
        case .menu(let new): menu = new
        case .changed: break
        default: try? await Task.sleep(for: .milliseconds(700))
        }
        guard !Task.isCancelled else { return .refused }
        let window = await read(acts: true, menu: menu, limit: WindowText.laterLimit)
        if let window, !Task.isCancelled { sent(window) }
        let now = window.map { "The window now:\n\($0.described)" } ?? "The window cannot be read any more."
        return switch outcome {
        case .done: .went("The step was done. \(now)")
        case .menu: .went("The menu was opened and closed again, and nothing was chosen. Items that are off or open another menu are not listed. \(now)")
        case .noMenu: .failed("The menu could not be read, and nothing was chosen. It may still be open, so the user may have to close it. \(now)")
        case .unclear: .went("The app did not confirm the step. Check whether it was done. \(now)")
        case .changed: .failed("Nothing was done, because the window has changed meanwhile. \(now)")
        case .elsewhere, .failed: .failed("The app refused the step. \(now)")
        }
    }
    private func agrees(to request: Request) async -> Bool {
        await withTaskCancellationHandler {
            guard !Task.isCancelled else { return false }
            return await withCheckedContinuation {
                decision = $0
                self.request = request
                showPanel()
            }
        } onCancel: {
            Task { @MainActor in self.decide(false, on: request) }
        }
    }
    func decide(_ agreed: Bool, on request: Request) {
        guard self.request?.id == request.id else { return }
        self.request = nil
        decision?.resume(returning: agreed)
        decision = nil
    }
}
