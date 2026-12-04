import Foundation
import MetricKit
import OSLog

/// Keeps a short on-device record of the hang and crash reports iOS delivers. Nothing is sent anywhere.
final class Diagnostics: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = Diagnostics()
    private static let log = Logger(subsystem: "webdevtrev.Lovelog", category: "diagnostics")

    static var fileURL: URL { URL.applicationSupportDirectory.appending(path: "diagnostics.log") }

    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            let summary = Self.summary(crashes: payload.crashDiagnostics?.count ?? 0, hangs: payload.hangDiagnostics?.count ?? 0,
                                       from: payload.timeStampBegin, to: payload.timeStampEnd)
            Self.log.error("\(summary, privacy: .public)")
            Self.append(summary + "\n" + String(decoding: payload.jsonRepresentation(), as: UTF8.self) + "\n", to: Self.fileURL)
        }
    }

    static func summary(crashes: Int, hangs: Int, from: Date, to: Date) -> String {
        "\(from.formatted(.iso8601)) to \(to.formatted(.iso8601)): \(crashes) crashes, \(hangs) hangs"
    }

    /// Appends, keeping only the newest `limit` bytes.
    static func append(_ text: String, to url: URL, limit: Int = 500_000) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = (try? Data(contentsOf: url)) ?? Data()
        data.append(Data(text.utf8))
        if data.count > limit { data = Data(data.suffix(limit)) }
        try? data.write(to: url, options: .atomic)
    }
}
