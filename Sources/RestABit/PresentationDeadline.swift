import Foundation

@MainActor
final class PresentationDeadline {
    enum Owner { case nudge, blink, practice, shoulders, rest }

    private var owner: Owner?
    private var task: Task<Void, Never>?

    func schedule(_ owner: Owner, after seconds: TimeInterval, perform: @escaping @MainActor () -> Void) {
        task?.cancel()
        self.owner = owner
        let clock = ContinuousClock()
        let due = clock.now.advanced(by: .seconds(seconds))
        task = Task { [weak self] in
            do {
                try await clock.sleep(until: due)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.owner = nil
            task = nil
            perform()
        }
    }

    func cancel(_ owner: Owner) {
        guard self.owner == owner else { return }
        task?.cancel()
        task = nil
        self.owner = nil
    }
}
