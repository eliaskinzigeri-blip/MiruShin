import AVFoundation
import Foundation
struct L: Decodable { let name: String; let url: String; let headers: [String: String] }
let list = try! JSONDecoder().decode([L].self, from: Data(contentsOf: URL(fileURLWithPath: "liens.json")))
func wait(_ s: Double, _ until: () -> Bool = { false }) { let end = Date().addingTimeInterval(s); while Date() < end && !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } }
for l in list {
  let t0 = Date()
  let asset = AVURLAsset(url: URL(string: l.url)!, options: ["AVURLAssetHTTPHeaderFieldsKey": l.headers])
  let item = AVPlayerItem(asset: asset)
  let out = AVPlayerItemVideoOutput(pixelBufferAttributes: nil); item.add(out)
  let p = AVPlayer(playerItem: item); p.isMuted = true; p.play()
  wait(25) { item.status == .failed || p.currentTime().seconds > 0.5 }
  let start = Date().timeIntervalSince(t0)
  if item.status == .failed || p.currentTime().seconds <= 0.5 { print("\(l.name) | ECHEC \(String(describing: item.error)) statut \(item.status.rawValue)"); continue }
  wait(8); let a = p.currentTime().seconds, size1 = item.presentationSize
  let target = item.duration.seconds / 2; var sought = false; let t1 = Date()
  p.seek(to: CMTime(seconds: target, preferredTimescale: 600)) { _ in sought = true }
  wait(25) { sought && p.currentTime().seconds > target + 0.5 }
  let seek = Date().timeIntervalSince(t1)
  wait(6); let b = p.currentTime().seconds
  let image = out.copyPixelBuffer(forItemTime: p.currentTime(), itemTimeForDisplay: nil) != nil
  let ev = item.accessLog()?.events ?? []
  print(String(format: "%@ | départ %.1fs | à 8s: %.1fs | image %.0fx%.0f puis %.0fx%.0f | saut %.1fs, +%.1fs | durée %.0fs | image décodée %@ | blocages %d | erreurs %d | débits %@", l.name, start, a, size1.width, size1.height, item.presentationSize.width, item.presentationSize.height, seek, b - target, item.duration.seconds, image ? "oui" : "non", ev.reduce(0) { $0 + max(0, $1.numberOfStalls) }, item.errorLog()?.events.count ?? 0, ev.map { String(Int($0.indicatedBitrate / 1000)) }.joined(separator: ",")))
  for e in (item.errorLog()?.events ?? []).prefix(3) { print("   ", e.errorStatusCode, e.errorDomain, e.errorComment ?? "") }
}
