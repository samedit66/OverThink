import Darwin
import Foundation

// One editor window per local user. A socket per PID avoids reusing a stale listener.
package enum SessionPort {
  private static var directory: URL {
    FileManager.default.temporaryDirectory.appending(path: "OverThink")
  }
  private static var unavailable: ProjectError { ProjectError("session_unavailable") }
  private static func openSocket(_ url: URL, server: Bool) throws -> Int32 {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let path = url.path.utf8CString
    guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw unavailable }
    withUnsafeMutableBytes(of: &address.sun_path) { target in
      path.withUnsafeBytes { target.copyBytes(from: $0) }
    }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw unavailable }
    let code = withUnsafePointer(to: &address) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        return server ? bind(fd, addr, size) : connect(fd, addr, size)
      }
    }
    guard code == 0 else {
      close(fd)
      throw unavailable
    }
    return fd
  }
  private static func configure(_ fd: Int32) throws {
    var uid: uid_t = 0
    var gid: gid_t = 0
    var one: Int32 = 1
    var timeout = timeval(tv_sec: 15, tv_usec: 0)
    guard getpeereid(fd, &uid, &gid) == 0, uid == getuid(),
      setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4) == 0,
      setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0,
      setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
    else { throw unavailable }
  }
  private static func receive(_ fd: Int32) throws -> Data {
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 65536)
    while data.count <= 64 * 1024 * 1024 {
      let n = read(fd, &buffer, buffer.count)
      guard n >= 0 else { throw unavailable }
      if n == 0 { return data }
      data.append(contentsOf: buffer.prefix(n))
    }
    throw unavailable
  }
  package static func listenForRequests(_ respond: @escaping @MainActor @Sendable (Data) -> Data)
    throws -> DispatchSourceRead
  {
    let fm = FileManager.default
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let attributes = try fm.attributesOfItem(atPath: directory.path)
    guard attributes[.type] as? FileAttributeType == .typeDirectory,
      attributes[.ownerAccountID] as? UInt32 == getuid()
    else { throw unavailable }
    let url = directory.appending(path: "\(getpid()).sock")
    // A previous process can have exited without unlinking its socket.
    if (try? fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSocket {
      try fm.removeItem(at: url)
    }
    let fd = try openSocket(url, server: true)
    guard listen(fd, 8) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
      close(fd)
      throw unavailable
    }
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global())
    source.setCancelHandler {
      close(fd)
      unlink(url.path)
    }
    source.setEventHandler {
      let peer = accept(fd, nil, nil)
      guard peer >= 0 else { return }
      DispatchQueue.global().async {
        defer { close(peer) }
        do {
          guard fcntl(peer, F_SETFL, 0) == 0 else { throw unavailable }
          try configure(peer)
          let data = try receive(peer)
          let reply = DispatchQueue.main.sync { respond(data) }
          try FileHandle(fileDescriptor: peer, closeOnDealloc: false).write(contentsOf: reply)
        } catch { return }
      }
    }
    source.resume()
    return source
  }
  package static func request(_ body: JSONObject) throws -> JSONObject? {
    let fm = FileManager.default
    guard fm.fileExists(atPath: directory.path) else { return nil }
    var matches = [JSONObject]()
    for url in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    where url.pathExtension == "sock" {
      guard let pid = Int32(url.deletingPathExtension().lastPathComponent), pid > 0 else {
        continue
      }
      if kill(pid, 0) == -1 && errno == ESRCH {
        continue
      }
      let fd = try openSocket(url, server: false)
      defer { close(fd) }
      try configure(fd)
      let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
      try handle.write(contentsOf: jsonData(body))
      shutdown(fd, SHUT_WR)
      let response = try jsonObject(receive(fd))
      if let error = response["error"] as? String { throw ProjectError(error) }
      if !response.isEmpty { matches.append(response) }
    }
    guard matches.count <= 1 else { throw unavailable }
    return matches.first
  }
}
