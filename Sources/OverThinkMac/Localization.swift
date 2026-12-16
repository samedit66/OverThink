import Foundation
import OverThinkCore

let appResources = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module

func localized(_ key: String) -> String {
  appResources.localizedString(forKey: key, value: nil, table: nil)
}

func errorMessage(_ error: Error) -> String {
  if let conflict = error as? Project.DiagramInUse {
    return localized(
      "Cannot delete the last view of classes used by the following diagrams or classes.") + "\n"
      + conflict.references.joined(separator: ", ")
  }
  if let failure = error as? ProjectFile.Failure {
    switch failure {
    case .locked: return localized("Another editor has locked the file.")
    case .conflict: return localized("The file changed on disk. Save a copy before reverting.")
    case .lostLock: return localized("File lock lost. Save a copy.")
    case .unsavedChanges: return localized("Unsaved changes")
    }
  }
  if let problem = error as? ProjectError { return diagnostic(problem.description) }
  return error.localizedDescription
}

// Only translate the diagnostic prefix. User text and identifiers remain verbatim.
func diagnostic(_ message: String) -> String {
  for prefix in [
    "Invalid signature on line", "Empty name for", "Invalid color", "Invalid style",
    "Invalid source link", "Invalid geometry for", "Invalid target for", "Invalid message",
    "Invalid fragment", "Unsupported version", "Unknown style", "Duplicate class",
  ]
  where message.hasPrefix(prefix + " ") {
    return localized(prefix) + message.dropFirst(prefix.count)
  }
  if let separator = message.firstIndex(of: ":") {
    return localized(String(message[..<separator])) + message[separator...]
  }
  return localized(message)
}
