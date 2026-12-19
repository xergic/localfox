import Darwin
import Foundation

/// One request and one reply per connection, each terminated by a half-close.
/// The endpoint is in Darwin's per-user directory, independent of shell TMPDIR.
public enum CLIChannel {
    static func path(pid: pid_t) throws -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard count > 1, count <= buffer.count else { throw CLIError("Cannot locate the user temporary directory.") }
        let directory = String(decoding: buffer.prefix(count - 1).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return directory + "localfox-\(pid).sock"
    }

    private static func openSocket(pid: pid_t, server: Bool) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let path = try path(pid: pid)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw CLIError("Localfox socket path is too long.")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.ENFILE) }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        let length = socklen_t(address.sun_len)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                server ? bind(descriptor, $0, length) : connect(descriptor, $0, length)
            }
        }
        guard result == 0 else {
            let code = errno
            close(descriptor)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        return descriptor
    }

    private static func configure(_ descriptor: Int32, timeout: Int) throws {
        var user: uid_t = 0
        var group: gid_t = 0
        var noSignal: Int32 = 1
        var limit = timeval(tv_sec: timeout, tv_usec: 0)
        guard getpeereid(descriptor, &user, &group) == 0, user == geteuid(),
              fcntl(descriptor, F_SETFL, 0) == 0,
              fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0,
              setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, 4) == 0,
              setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size)) == 0,
              setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size)) == 0 else {
            throw CLIError("Could not establish a private Localfox connection.")
        }
    }

    private static func receive<T: Decodable>(_ descriptor: Int32, limit: Int) throws -> T {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            guard count >= 0 else { throw CLIError("Localfox connection interrupted. Check localfox list before retrying.") }
            if count == 0 { break }
            guard data.count + count <= limit else { throw CLIError("Message too large. Narrow the service selection.") }
            data.append(buffer, count: count)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func send(_ value: some Encodable, to descriptor: Int32) throws {
        let data = try JSONEncoder().encode(value)
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let sent = write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
                guard sent > 0 else { throw CLIError("Localfox disconnected before the message was sent.") }
                offset += sent
            }
        }
        shutdown(descriptor, SHUT_WR)
    }

    public static func call(_ request: CLIRequest, pid: pid_t) throws -> CLIReply {
        let descriptor = try openSocket(pid: pid, server: false)
        defer { close(descriptor) }
        try configure(descriptor, timeout: 90)
        var peer: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERPID, &peer, &size) == 0, peer == pid else {
            throw CLIError("The connection does not belong to the running Localfox app.")
        }
        try send(request, to: descriptor)
        return try receive(descriptor, limit: 4 * 1024 * 1024)
    }

    public static func listen(
        handle: @escaping @Sendable (CLIRequest) async -> CLIReply
    ) throws -> DispatchSourceRead {
        let path = try path(pid: getpid())
        // A previous app crash may have left this PID's socket behind.
        var info = stat()
        if lstat(path, &info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFSOCK {
            unlink(path)
        }
        let listener = try openSocket(pid: getpid(), server: true)
        guard chmod(path, 0o600) == 0, Darwin.listen(listener, 8) == 0, fcntl(listener, F_SETFL, O_NONBLOCK) == 0 else {
            close(listener)
            unlink(path)
            throw CLIError("Could not listen for Localfox CLI commands.")
        }
        let queue = DispatchQueue(label: "net.kandera.Localfox.cli")
        let source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: queue)
        source.setCancelHandler {
            close(listener)
            unlink(path)
        }
        let slots = DispatchSemaphore(value: 8)
        source.setEventHandler {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            guard slots.wait(timeout: .now()) == .success else { close(client); return }
            DispatchQueue.global().async {
                let request: CLIRequest
                do {
                    try configure(client, timeout: 3)
                    request = try receive(client, limit: 8192)
                    try request.validate()
                } catch {
                    respond(.failure(error.localizedDescription), to: client, slots: slots)
                    return
                }
                Task {
                    let reply = await handle(request)
                    DispatchQueue.global().async { respond(reply, to: client, slots: slots) }
                }
            }
        }
        source.resume()
        return source
    }

    private static func respond(_ reply: CLIReply, to client: Int32, slots: DispatchSemaphore) {
        defer { close(client); slots.signal() }
        // The CLI can exit while the app is starting services. There is no client left to report to.
        try? send(reply, to: client)
    }
}
