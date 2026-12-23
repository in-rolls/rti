// Only return form labels. Full OCR text can contain names, addresses and payment details.
import AVFoundation
import Foundation
import Vision

let patterns = [
    ("text", #"upto\s+([1-9]\d{0,4} (?:words|characters|choracters))\b"#),
    ("counter", #"\b(\d{1,5}/\d{1,5} (?:words|characters) entered)\b"#),
    ("pdf", #"(only pdf\s*upto [1-9]\d? mb)\b"#),
    ("challenge", #"\b(enter (?:captcha|security) code)\b"#),
    ("otp", #"\b(enter otp number|enter otp|submit otp)\b"#),
    ("upi", #"(?:\b|other)(upi)(?:\b|displ)"#)
].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let duration = asset.duration.seconds
guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.maximumSize = CGSize(width: 1600, height: 1200)
let selected = CommandLine.arguments.dropFirst(2).compactMap { Int($0) }
let times = selected.isEmpty ? Array(stride(from: 2, to: Int(duration), by: 10)) : selected
for second in times {
    try autoreleasepool {
        let time = CMTime(seconds: Double(second), preferredTimescale: 600)
        let frame = try generator.copyCGImage(at: time, actualTime: nil)
        let request = VNRecognizeTextRequest()
        try VNImageRequestHandler(cgImage: frame).perform([request])
        for region in request.results ?? [] {
            guard let line = region.topCandidates(1).first?.string.lowercased() else { continue }
            for (field, regex) in patterns {
                let range = NSRange(line.startIndex..., in: line)
                if let hit = regex.firstMatch(in: line, range: range),
                   let span = Range(hit.range(at: 1), in: line) {
                    print("\(second)\t\(field)\t\(line[span])")
                }
            }
        }
    }
}
