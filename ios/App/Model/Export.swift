import DogEarthCore
import Foundation
import SwiftData

extension AppModel {
    /// 모든 기록을 폴더 하나로 모아 압축한다. 다른 앱에서도 읽을 수 있게 JSON, GPX, JPEG로 쓴다.
    func exportAll() async -> URL? {
        struct DogOut: Encodable { var id: UUID, name: String, breed: String, birthday: Date, isBirthdayEstimated: Bool }
        struct WalkOut: Encodable { var id: UUID, startedAt: Date, endedAt: Date, seconds: Double, meters: Double, dogs: [UUID], mood: String?, friendDog: String?, memo: String, marks: [WalkMark], route: String?, photos: [String] }
        struct NoteOut: Encodable { var date: Date, kind: String, text: String, kg: Double?, dog: UUID? }
        struct DayOut: Encodable { var title: String, date: Date, yearly: Bool, dog: UUID? }
        struct GrowthOut: Encodable { var dog: UUID?, months: Double, photo: String }
        struct All: Encodable { var dogs: [DogOut], walks: [WalkOut], notes: [NoteOut], specialDays: [DayOut], growthPhotos: [GrowthOut] }

        let fm = FileManager.default
        let dir = URL.temporaryDirectory.appendingPathComponent("DogEarth 기록")
        do {
            try? fm.removeItem(at: dir)
            for d in ["routes", "photos"] { try fm.createDirectory(at: dir.appendingPathComponent(d), withIntermediateDirectories: true) }
            func write(_ p: Photo) throws -> String {
                let name = "photos/\(p.id.uuidString).jpg"
                try p.data.write(to: dir.appendingPathComponent(name))
                return name
            }
            var walks: [WalkOut] = []
            for w in fetch(FetchDescriptor<Walk>(sortBy: [SortDescriptor(\.startedAt)])) {
                // 몇 년 치를 묶는 동안에도 화면이 움직이게 산책마다 자리를 내준다.
                await Task.yield()
                let segments = w.segments
                var route: String?
                if !segments.isEmpty {
                    route = "routes/\(w.id.uuidString).gpx"
                    try GPX.document(name: w.startedAt.formatted(.iso8601), segments: segments).write(to: dir.appendingPathComponent(route!), atomically: true, encoding: .utf8)
                }
                walks.append(WalkOut(id: w.id, startedAt: w.startedAt, endedAt: w.endedAt, seconds: w.elapsed, meters: w.distance, dogs: w.dogIDs, mood: w.mood, friendDog: w.friendDog, memo: w.memo, marks: w.marks, route: route, photos: try w.sortedPhotos.map(write)))
            }
            let all = All(
                dogs: fetch(FetchDescriptor<Dog>()).map { DogOut(id: $0.id, name: $0.name, breed: $0.breed.name, birthday: $0.birthday, isBirthdayEstimated: $0.isBirthdayEstimated) },
                walks: walks,
                notes: fetch(FetchDescriptor<CareNote>()).map { NoteOut(date: $0.date, kind: $0.kind.title, text: $0.text, kg: $0.value, dog: $0.dogID) },
                specialDays: fetch(FetchDescriptor<SpecialDay>()).map { DayOut(title: $0.title, date: $0.date, yearly: $0.isYearly, dog: $0.dogID) },
                growthPhotos: try fetch(FetchDescriptor<Photo>()).filter { $0.growthMonths != nil }.map { GrowthOut(dog: $0.dogID, months: $0.growthMonths ?? 0, photo: try write($0)) })
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            e.dateEncodingStrategy = .iso8601
            try e.encode(all).write(to: dir.appendingPathComponent("dogearth.json"))

            // 폴더를 읽기로 조정하면 시스템이 zip으로 묶어 준다.
            let out = await Task.detached { Self.zip(dir) }.value
            try? fm.removeItem(at: dir)
            if out == nil { notice = "기록을 묶지 못했어요. 아이폰 저장 공간을 확인해 주세요." }
            return out
        } catch {
            notice = "기록을 내보내지 못했어요. 아이폰 저장 공간을 확인해 주세요."
            return nil
        }
    }

    nonisolated private static func zip(_ dir: URL) -> URL? {
        var out: URL?
        var coordination: NSError?
        NSFileCoordinator().coordinate(readingItemAt: dir, options: .forUploading, error: &coordination) { zip in
            let target = URL.temporaryDirectory.appendingPathComponent("DogEarth 기록.zip")
            try? FileManager.default.removeItem(at: target)
            if (try? FileManager.default.copyItem(at: zip, to: target)) != nil { out = target }
        }
        return out
    }
}
