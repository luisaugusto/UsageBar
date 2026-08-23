import Foundation

final class KeychainReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private let data: Data
    private var count = 0

    init(data: Data) {
        self.data = data
    }

    func read() -> Data {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return data
    }

    var readCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}
