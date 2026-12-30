/// Runs one asynchronous job at a time and always finishes with the newest value: what arrives during a run waits,
/// and only the last of it runs next. Two overlapping runs could otherwise end with the older one on top.
@MainActor
public final class LatestOnly<Value: Sendable> {
    private let job: @MainActor (Value) async -> Void
    private var next: Value?
    private var running: Task<Void, Never>?

    public init(_ job: @escaping @MainActor (Value) async -> Void) { self.job = job }

    /// Returns when this value, or a newer one that replaced it, is done.
    public func submit(_ value: Value) async {
        next = value
        if running == nil {
            running = Task {
                while let v = next {
                    next = nil
                    await job(v)
                }
                running = nil
            }
        }
        await running?.value
    }

    /// Drops what waits and lets the current run end.
    public func cancel() async {
        next = nil
        await running?.value
    }
}
