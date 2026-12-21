import AVFoundation
import OverThinkCore
import SwiftUI

struct InputField: View {
  let label: String
  @Binding var text: String
  @State private var recorder: AVAudioRecorder?
  @State private var error: String?
  @State private var job: Task<Void, Never>?
  @AppStorage("localTranscriber") private var binary = ""
  @AppStorage("parakeetV3Directory") private var directory = ""
  var body: some View {
    VStack(alignment: .leading) {
      HStack(alignment: .bottom) {
        TextField(label, text: $text, axis: .vertical).lineLimit(3...7).textFieldStyle(
          .roundedBorder)
        if job != nil {
          ProgressView().controlSize(.small)
        } else {
          Button {
            job = Task {
              await toggle()
              job = nil
            }
          } label: {
            Image(systemName: recorder == nil ? "mic.fill" : "stop.circle.fill").foregroundStyle(
              recorder == nil ? Color.secondary : Color.red)
          }.buttonStyle(.borderless).help("Parakeet TDT v3").contextMenu {
            Button("Настроить диктовку…") { _ = configure() }
          }
        }
      }
      if let recorder {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
          HStack {
            Text(String(format: "%.1f с", recorder.currentTime))
            ProgressView(value: level(recorder))
            Button("Отмена") { cancel() }.keyboardShortcut(.cancelAction)
          }
        }
      }
      if let error { Text(error).foregroundStyle(.red).font(.caption) }
    }.onDisappear { cancel() }
  }
  private func level(_ r: AVAudioRecorder) -> Double {
    r.updateMeters()
    return pow(10, Double(r.averagePower(forChannel: 0)) / 20)
  }
  private func cancel() {
    job?.cancel()
    recorder?.stop()
    recorder?.deleteRecording()
    recorder = nil
  }
  private func configure() -> Bool {
    let picker = NSOpenPanel()
    picker.message =
      "Выберите доверенный исполняемый файл fluidaudiocli для локального распознавания"
    guard picker.runModal() == .OK, let tool = picker.url,
      tool.lastPathComponent == "fluidaudiocli",
      FileManager.default.isExecutableFile(atPath: tool.path)
    else { return false }
    let model = NSOpenPanel()
    model.canChooseFiles = false
    model.canChooseDirectories = true
    model.message = "Выберите локальную модель Parakeet TDT v3 (Core ML)"
    guard model.runModal() == .OK, let url = model.url else { return false }
    binary = tool.path
    directory = url.path
    return true
  }
  private func toggle() async {
    error = nil
    do {
      if let recorder {
        recorder.stop()
        self.recorder = nil
        let wav = recorder.url
        let tool = binary
        let model = directory
        let transcript = try await Task.detached {
          let out = wav.appendingPathExtension("json")
          defer {
            try? FileManager.default.removeItem(at: wav)
            try? FileManager.default.removeItem(at: out)
          }
          let p = Process()
          p.executableURL = URL(fileURLWithPath: tool)
          p.arguments = [
            "transcribe", wav.path, "--model-version", "v3", "--local-model-dir", model,
            "--output-json", out.path,
          ]
          p.standardOutput = FileHandle.nullDevice
          p.standardError = FileHandle.nullDevice
          try p.run()
          p.waitUntilExit()
          guard p.terminationStatus == 0,
            let value = try jsonObject(Data(contentsOf: out))["text"] as? String
          else { throw ProjectError("Не удалось распознать речь") }
          return value
        }.value
        if !Task.isCancelled { text += (text.isEmpty ? "" : " ") + transcript }
      } else {
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
          throw ProjectError("Запустите OverThink.app")
        }
        guard (!binary.isEmpty && !directory.isEmpty) || configure() else { return }
        guard await AVCaptureDevice.requestAccess(for: .audio), !Task.isCancelled else {
          throw ProjectError("Нет доступа к микрофону")
        }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        let r = try AVAudioRecorder(
          url: url,
          settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
          ])
        r.isMeteringEnabled = true
        guard r.record() else {
          r.deleteRecording()
          throw ProjectError("Ошибка записи")
        }
        recorder = r
      }
    } catch { self.error = errorMessage(error) }
  }
}
