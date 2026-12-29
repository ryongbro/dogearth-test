// 음식 안내에 적은 분류 이름이 애플 분류기에 실제로 있는지 확인한다. macOS에서만 돈다.
import Foundation
import Vision

let known = Set(try VNClassifyImageRequest().supportedIdentifiers())
let source = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
var missing: [String] = []
for line in source.split(separator: "\n") where line.trimmingCharacters(in: .whitespaces).hasPrefix(".init(\"") {
    guard let last = line.range(of: "[", options: .backwards) else { continue }
    missing += line[last.upperBound...].split(separator: "\"").map(String.init).filter { $0.allSatisfy { $0.isLetter || $0 == "_" } && !$0.isEmpty && !known.contains($0) }
}
print("분류기가 아는 이름 \(known.count)개. 없는 이름: \(missing)")
print("전체:", known.sorted().joined(separator: " "))
if !missing.isEmpty { exit(1) }
