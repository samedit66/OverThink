import Darwin
// Compiled against the release library by scripts/check-recovery.sh.
import Foundation
import OverThinkCore

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let url = folder.appending(path: "Crash.ot")
if CommandLine.arguments.count == 3 {
  let session = try ProjectFile(url)
  try session.update { try $0.addingDiagram("Unsaved work", kind: .sequence) }
  let draft = try RecoveryDraft(directory: folder, project: session.project)
  try session.update { try $0.addingDiagram("Second edit", kind: .class) }
  try draft.checkpoint(session.project)
  // Abrupt exit bypasses deinit, as with a process crash.
  _exit(70)
}
let original = try Data(contentsOf: url)
let child = Process()
child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
child.arguments = [folder.path, "writer"]
try child.run()
child.waitUntilExit()
let session = try ProjectFile(url)
let after = try Data(contentsOf: url)
guard child.terminationStatus == 70, after == original, let token = session.abandonedOwner,
  let path = try FileManager.default.contentsOfDirectory(
    at: folder, includingPropertiesForKeys: nil
  ).first(where: { $0.lastPathComponent.hasPrefix("Draft-") })
else { exit(1) }
let recovered = try RecoveryDraft.read(path)
guard recovered.diagrams.count == session.project.diagrams.count + 2,
  recovered.diagrams.last?.name == "Second edit"
else { exit(1) }
try session.releaseAbandonedLock(confirmedOwner: token)
try session.update { _ in recovered }
try session.save()
let reopened = try ProjectFile(url)
guard !reopened.isLocked, reopened.project.diagrams.last?.name == "Second edit" else { exit(1) }
print("Crash recovery and abandoned lock checks passed")
