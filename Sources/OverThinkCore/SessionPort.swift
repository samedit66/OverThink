import CoreFoundation
import Foundation

// The editor owns a single window. The port lives in the user's bootstrap namespace.
package enum SessionPort {
  package static var name: CFString { "local.overthink.session.v1.\(getuid())" as CFString }
  package static func request(_ body: JSONObject) throws -> JSONObject? {
    guard let port = CFMessagePortCreateRemote(nil, name) else { return nil }
    var reply: Unmanaged<CFData>?
    let status = CFMessagePortSendRequest(
      port, 1, try jsonData(body) as CFData, 3, 20, CFRunLoopMode.defaultMode.rawValue, &reply)
    guard status == kCFMessagePortSuccess, let data = reply?.takeRetainedValue() else {
      throw ProjectError("session_unavailable")
    }
    let response = try jsonObject(data as Data)
    if let error = response["error"] as? String { throw ProjectError(error) }
    return response
  }
}
