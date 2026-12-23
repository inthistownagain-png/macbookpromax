import Foundation

/// Keeps the password out of swap and wipes it when released. Swift still makes short-lived
/// copies when the text is used, so this narrows the exposure but can't remove it.
final class SecretBytes: @unchecked Sendable {
    private let memory: UnsafeMutableRawBufferPointer

    init(_ text: String) {
        let bytes = Array(text.utf8)
        memory = .allocate(byteCount: max(bytes.count, 1), alignment: 16)
        memory.initializeMemory(as: UInt8.self, repeating: 0)
        mlock(memory.baseAddress!, memory.count)
        memory.copyBytes(from: bytes)
        count = bytes.count
    }
    private let count: Int

    var string: String { String(decoding: memory.prefix(count), as: UTF8.self) }

    deinit {
        memset_s(memory.baseAddress!, memory.count, 0, memory.count)
        munlock(memory.baseAddress!, memory.count)
        memory.deallocate()
    }
}
