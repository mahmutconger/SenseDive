import Darwin
import Foundation

/// Receives short messages from programs of the same user on this Mac, through a Unix socket.
/// It is a file, not a network port. It cannot tell which program of the user is sending.
public final class LocalInbox {
    private static let limit = 1 << 20
    private let path: String
    private let source: any DispatchSourceRead

    /// Nil if the socket cannot be opened, for example because another copy of the app uses it.
    public init?(path: String, receive: @escaping @Sendable (Data) -> Void) {
        guard var address = Self.address(path) else { return nil }
        let folder = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        guard chmod(folder, 0o700) == 0 else { return nil }
        // A socket left by a crash refuses connections. Nothing else is ever removed.
        var info = stat()
        if lstat(path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFSOCK, !Self.isOpen(path) else { return nil }
            unlink(path)
        }
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { return nil }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, size) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(listener, 8) == 0,
              fcntl(listener, F_SETFL, O_NONBLOCK) == 0 else {
            Darwin.close(listener)
            if bound == 0 { unlink(path) }
            return nil
        }
        self.path = path
        source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: DispatchQueue(label: "SenseDive.inbox"))
        source.setEventHandler {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            defer { Darwin.close(client) }
            if let message = Self.read(client), !message.isEmpty { receive(message) }
        }
        source.setCancelHandler { Darwin.close(listener) }
        source.activate()
    }
    deinit { close() }
    public func close() {
        guard !source.isCancelled else { return }
        unlink(path)
        source.cancel()
    }

    /// Returns false at once if nothing is listening. Otherwise waits briefly until the message was read.
    @discardableResult public static func send(_ data: Data, to path: String) -> Bool {
        guard let client = connection(to: path) else { return false }
        defer { Darwin.close(client) }
        // A closed receiver must give an error, not end this program.
        var on: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        limitTime(client, SO_SNDTIMEO)
        limitTime(client, SO_RCVTIMEO)
        var rest = data[...]
        while !rest.isEmpty {
            let sent = rest.withUnsafeBytes { Darwin.send(client, $0.baseAddress, $0.count, 0) }
            guard sent > 0 else { return false }
            rest = rest.dropFirst(sent)
        }
        // Closing before the receiver has accepted the connection could lose the message.
        // The receiver closes its side when it is done.
        shutdown(client, SHUT_WR)
        var end: UInt8 = 0
        return recv(client, &end, 1, 0) == 0
    }

    private static func isOpen(_ path: String) -> Bool {
        guard let client = connection(to: path) else { return false }
        Darwin.close(client)
        return true
    }
    private static func connection(to path: String) -> Int32? {
        guard var address = address(path) else { return nil }
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0 else { return nil }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, size) }
        }
        guard connected == 0 else {
            Darwin.close(client)
            return nil
        }
        return client
    }

    /// The whole message, or nil if it is too large, too slow or from another user.
    private static func read(_ client: Int32) -> Data? {
        var user = uid_t(), group = gid_t()
        guard getpeereid(client, &user, &group) == 0, user == geteuid(),
              fcntl(client, F_SETFL, 0) == 0 else { return nil }
        limitTime(client, SO_RCVTIMEO)
        let deadline = ContinuousClock.now + .seconds(2)
        var message = Data()
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        while ContinuousClock.now < deadline {
            let count = recv(client, &buffer, buffer.count, 0)
            if count == 0 { return message }
            guard count > 0, message.count + count <= limit else { return nil }
            message.append(contentsOf: buffer[..<count])
        }
        return nil
    }
    private static func limitTime(_ socket: Int32, _ option: Int32) {
        var time = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, option, &time, socklen_t(MemoryLayout<timeval>.size))
    }
    private static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        // The system allows about 100 bytes, and the last one must stay zero.
        guard !bytes.isEmpty, bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }
}
