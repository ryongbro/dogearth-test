import Foundation

/// 산책 이벤트를 한 줄씩 파일에 덧붙인다. 쓰는 도중 앱이 꺼지면 마지막 줄만 잃는다.
public final class WalkJournal {
    public let url: URL
    private let encoder: JSONEncoder
    private var handle: FileHandle?

    public init(url: URL) {
        self.url = url
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
    }

    deinit { try? handle?.close() }

    /// 새 산책을 시작한다. 남아 있던 기록은 지우므로, 먼저 `load`로 확인해야 한다.
    public func begin(_ event: WalkEvent) throws {
        try close()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try line(event).write(to: url, options: .atomic)
    }

    public func append(_ event: WalkEvent) throws {
        if handle == nil {
            let h = try FileHandle(forUpdating: url)
            // 끊긴 마지막 줄 뒤에 바로 이어 쓰면 새 줄까지 깨지므로 줄을 바꾼다.
            let end = try h.seekToEnd()
            if end > 0 {
                try h.seek(toOffset: end - 1)
                let last = try h.read(upToCount: 1)
                try h.seekToEnd()
                if last != Data([0x0A]) { try h.write(contentsOf: Data([0x0A])) }
            }
            handle = h
        }
        try handle?.write(contentsOf: line(event))
    }

    /// 저장된 이벤트를 읽는다. 깨진 줄은 건너뛴다.
    public func load() -> [WalkEvent] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(WalkEvent.self, from: Data($0)) }
    }

    public func clear() throws {
        try close()
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    private func close() throws {
        try handle?.close()
        handle = nil
    }

    private func line(_ event: WalkEvent) throws -> Data {
        var data = try encoder.encode(event)
        data.append(0x0A)
        return data
    }
}
