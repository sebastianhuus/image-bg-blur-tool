import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UniformTypeIdentifiers

// Headless checks of the image pipeline. Usage: tests/run.sh [outDir]
// Writes sample outputs to outDir (default: build/test-output) for eyeballing.

var failures = 0
func check(_ ok: Bool, _ message: String) {
    print(ok ? "PASS  \(message)" : "FAIL  \(message)")
    if !ok { failures += 1 }
}

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/test-output")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

// Sharp synthetic source, deliberately not a multiple of 1200 and bigger than it (1800x1300).
func makeSource() -> CIImage {
    let size = CGRect(x: 0, y: 0, width: 1800, height: 1300)
    let checker = CIFilter.checkerboardGenerator()
    checker.width = 90
    checker.color0 = CIColor(red: 0.9, green: 0.9, blue: 0.85)
    checker.color1 = CIColor(red: 0.1, green: 0.15, blue: 0.5)
    return checker.outputImage!.cropped(to: size)
}

// Pixel access: render to RGBA8 and read it back.
func pixels(_ image: CIImage) -> (w: Int, h: Int, data: [UInt8]) {
    let w = Int(image.extent.width), h = Int(image.extent.height)
    var data = [UInt8](repeating: 0, count: w * h * 4)
    Processor.context.render(image, toBitmap: &data, rowBytes: w * 4,
                             bounds: image.extent, format: .RGBA8,
                             colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    return (w, h, data)
}

/// Mean absolute difference between horizontally adjacent pixels (green channel): high = sharp or noisy.
func detail(_ p: (w: Int, h: Int, data: [UInt8])) -> Double {
    var total = 0.0, n = 0.0
    for y in stride(from: 0, to: p.h, by: 3) {
        for x in 0..<(p.w - 1) {
            let a = Double(p.data[(y * p.w + x) * 4 + 1]), b = Double(p.data[(y * p.w + x + 1) * 4 + 1])
            total += abs(a - b); n += 1
        }
    }
    return total / n
}

/// Std deviation of the green channel inside a small patch (flat area after blur => measures grain).
func patchStdDev(_ p: (w: Int, h: Int, data: [UInt8]), x0: Int, y0: Int, size: Int) -> Double {
    var values = [Double]()
    for y in y0..<(y0 + size) { for x in x0..<(x0 + size) { values.append(Double(p.data[(y * p.w + x) * 4 + 1])) } }
    let mean = values.reduce(0, +) / Double(values.count)
    return (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()
}

func save(_ image: CIImage, _ name: String) {
    if let data = Processor.encode(image, as: .png) { try? data.write(to: outDir.appendingPathComponent(name)) }
}

let source = makeSource()
save(source, "0-source.png")

let sharp = Processor.render(source, settings: Settings(blur: 0, grain: 0))
let blurred = Processor.render(source, settings: Settings(blur: 0.6, grain: 0))
let grainy = Processor.render(source, settings: Settings(blur: 0.6, grain: 0.5))
let grainyMax = Processor.render(source, settings: Settings(blur: 0.6, grain: 1))
let grainOnly = Processor.render(source, settings: Settings(blur: 0, grain: 0.5))
save(blurred, "1-blur-only.png"); save(grainy, "2-blur-grain.png"); save(grainyMax, "3-blur-maxgrain.png")

// Output size equals input size.
for (name, img) in [("sharp", sharp), ("blurred", blurred), ("grainy", grainy)] {
    check(img.extent == source.extent, "\(name): output extent \(Int(img.extent.width))x\(Int(img.extent.height)) equals input")
}

let pSource = pixels(source), pSharp = pixels(sharp), pBlur = pixels(blurred)
let pGrain = pixels(grainy), pGrainMax = pixels(grainyMax)

// Blur 0 + grain 0 is the identity (to rounding).
let identityDiff = zip(pSource.data, pSharp.data).map { abs(Int($0) - Int($1)) }.max() ?? 0
check(identityDiff <= 1, "blur 0, grain 0 leaves the image unchanged (max channel diff \(identityDiff))")

// Blur removes detail.
let dSource = detail(pSource), dBlur = detail(pBlur)
check(dBlur < dSource * 0.05, String(format: "blur lowers edge detail (%.2f -> %.3f)", dSource, dBlur))

// Grain adds variance in a flat (blurred) patch and scales with the slider.
let sBlur = patchStdDev(pBlur, x0: 800, y0: 600, size: 64)
let sGrain = patchStdDev(pGrain, x0: 800, y0: 600, size: 64)
let sMax = patchStdDev(pGrainMax, x0: 800, y0: 600, size: 64)
check(sBlur < 1.0, String(format: "blur-only patch is flat (std %.2f)", sBlur))
check(sGrain > sBlur + 5, String(format: "grain 0.5 adds noise (std %.2f vs %.2f)", sGrain, sBlur))
check(sMax > sGrain * 1.3, String(format: "grain 1.0 is stronger than 0.5 (std %.2f vs %.2f)", sMax, sGrain))

// Grain is monochrome: R, G and B noise deviations match in a flat patch.
func channelDev(_ p: (w: Int, h: Int, data: [UInt8]), _ c: Int) -> [Double] {
    var v = [Double]()
    for y in 600..<664 { for x in 800..<864 { v.append(Double(p.data[(y * p.w + x) * 4 + c])) } }
    return v
}
let r = channelDev(pGrain, 0), g = channelDev(pGrain, 1)
let mr = r.reduce(0, +) / Double(r.count), mg = g.reduce(0, +) / Double(g.count)
let cov = zip(r, g).map { ($0 - mr) * ($1 - mg) }.reduce(0, +) / Double(r.count)
let corr = cov / (patchStdDev(pGrain, x0: 800, y0: 600, size: 64) * { () -> Double in
    (r.map { ($0 - mr) * ($0 - mr) }.reduce(0, +) / Double(r.count)).squareRoot() }())
check(corr > 0.8, String(format: "grain is monochrome (R/G noise correlation %.2f)", corr))

// Grain does not shift overall brightness much.
func meanGreen(_ p: (w: Int, h: Int, data: [UInt8])) -> Double {
    var t = 0.0; var i = 1; while i < p.data.count { t += Double(p.data[i]); i += 4 }
    return t / Double(p.w * p.h)
}
check(abs(meanGreen(pGrain) - meanGreen(pBlur)) < 4, String(format: "grain keeps brightness (%.1f vs %.1f)", meanGreen(pGrain), meanGreen(pBlur)))

// Preview matches export: the downscaled preview and the full-res render show the same blur/grain look.
let preview = Processor.render(Processor.downscaled(source, maxSide: Processor.referenceSide), settings: Settings(blur: 0.6, grain: 0.5))
check(max(preview.extent.width, preview.extent.height) == Processor.referenceSide, "preview is downscaled to \(Int(Processor.referenceSide))px")
let pPrev = pixels(preview)
let ratio = patchStdDev(pPrev, x0: 530, y0: 400, size: 43) / patchStdDev(pGrain, x0: 800, y0: 600, size: 64)
check(ratio > 0.7 && ratio < 1.4, String(format: "preview grain strength is comparable to export (ratio %.2f)", ratio))
save(preview, "4-preview.png")

// Round trip through PNG and JPEG encoders.
check(Processor.encode(grainy, as: .png)?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true, "PNG encoding produces a PNG")
check(Processor.encode(grainy, as: .jpeg)?.starts(with: [0xFF, 0xD8]) == true, "JPEG encoding produces a JPEG")

// Loading from disk keeps dimensions.
let url = outDir.appendingPathComponent("0-source.png")
if let loaded = Processor.load(url) {
    check(loaded.extent.size == source.extent.size, "loading a PNG from disk keeps its size")
} else {
    check(false, "loading a PNG from disk")
}
_ = grainOnly

print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
