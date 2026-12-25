import Foundation

/// Reads the current track title from ICY metadata embedded in SHOUTcast/Icecast radio streams.
/// The request opts in with `Icy-MetaData: 1`; the stream inserts a `StreamTitle='...'`
/// block every `icy-metaint` audio bytes. The title is reported again each time it changes.
final class RadioMetadataReader: NSObject, URLSessionDataDelegate {
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var metaint = 0
    private var audioRemaining = 0
    private var metadataRemaining = 0
    private var metadata = Data()
    private var lastTitle: String?
    private let finishLock = NSLock()
    private var finished = false
    private let onTitle: (String) -> Void
    private let onFinish: (Bool) -> Void

    init(url: URL, timeout: TimeInterval = 12, onTitle: @escaping (String) -> Void, onFinish: @escaping (Bool) -> Void) {
        self.onTitle = onTitle
        self.onFinish = onFinish
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = 0
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        request.setValue("OpenPod", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request)
        self.task = task
        task.resume()
    }

    func cancel() { finish(false) }

    private func finish(_ received: Bool) {
        finishLock.lock()
        let alreadyFinished = finished
        finished = true
        finishLock.unlock()
        guard !alreadyFinished else { return }
        task?.cancel()
        session?.invalidateAndCancel()
        task = nil
        session = nil
        let onFinish = self.onFinish
        DispatchQueue.main.async { onFinish(received) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let interval = http.value(forHTTPHeaderField: "icy-metaint").flatMap(Int.init),
              interval > 0 else {
            completionHandler(.cancel)
            finish(false)
            return
        }
        metaint = interval
        audioRemaining = interval
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !finished, metaint > 0 else { return }
        for byte in data {
            if metadataRemaining > 0 {
                metadata.append(byte)
                metadataRemaining -= 1
                if metadataRemaining == 0 {
                    let title = Self.title(from: metadata)
                    metadata.removeAll(keepingCapacity: true)
                    audioRemaining = metaint
                    if let title, title != lastTitle {
                        lastTitle = title
                        let onTitle = self.onTitle
                        DispatchQueue.main.async { onTitle(title) }
                    }
                }
            } else if audioRemaining > 0 {
                audioRemaining -= 1
            } else {
                let length = Int(byte) * 16
                if length == 0 { audioRemaining = metaint } else { metadataRemaining = length }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(lastTitle != nil)
    }

    static func title(from data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
        for quote in ["'", "\""] {
            let marker = "StreamTitle=\(quote)"
            guard let start = text.range(of: marker) else { continue }
            let rest = text[start.upperBound...]
            guard let end = rest.firstIndex(of: Character(quote)) else { continue }
            let title = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty { return title }
        }
        return nil
    }
}

enum RadioMetadata {
    /// Opens an ICY metadata connection for the station and reports each new
    /// `StreamTitle` until the stream ends or the surrounding task is cancelled.
    /// Returns true when at least one title was received.
    static func stream(for url: URL, timeout: TimeInterval = 12, onTitle: @escaping (String) -> Void) async -> Bool {
        let box = ReaderBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                let reader = RadioMetadataReader(url: url, timeout: timeout, onTitle: onTitle) { received in
                    continuation.resume(returning: received)
                }
                box.set(reader)
                if Task.isCancelled { reader.cancel() }
            }
        } onCancel: {
            box.cancel()
        }
    }
}

private final class ReaderBox: @unchecked Sendable {
    private let lock = NSLock()
    private var reader: RadioMetadataReader?
    private var cancelled = false

    func set(_ reader: RadioMetadataReader) {
        lock.lock(); defer { lock.unlock() }
        if cancelled { reader.cancel() } else { self.reader = reader }
    }

    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        reader?.cancel()
        reader = nil
    }
}
