import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UniformTypeIdentifiers

/// Both values are normalised 0...1 (the slider positions).
struct Settings: Equatable {
    var blur: Double = 0.7
    var grain: Double = 0.4
}

/// Image pipeline shared by the live preview and the full-resolution export.
/// No UI code in here so it can be compiled into the headless test as well.
enum Processor {
    /// Width the grain is designed for. Larger images get proportionally larger grain
    /// so an export looks like the preview, just sharper.
    static let referenceSide: CGFloat = 1200
    /// Blur sigma at slider = 1, as a fraction of the image's shorter side.
    static let maxBlurFraction: CGFloat = 0.15

    static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
    ])

    /// Loads an image with EXIF orientation applied and the origin moved to (0, 0).
    static func load(_ url: URL) -> CIImage? {
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        let e = image.extent
        guard e.width >= 1, e.height >= 1, e.width.isFinite, e.height.isFinite else { return nil }
        return image.transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y))
    }

    /// Scales so the longer side is at most `maxSide`. Never upsamples.
    static func downscaled(_ image: CIImage, maxSide: CGFloat) -> CIImage {
        let longSide = max(image.extent.width, image.extent.height)
        guard longSide > maxSide else { return image }
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        filter.scale = Float(maxSide / longSide)
        filter.aspectRatio = 1
        return filter.outputImage ?? image
    }

    /// Grain scale for an image of this size (1 for anything up to `referenceSide`).
    static func grainScale(for image: CIImage) -> CGFloat {
        max(1, max(image.extent.width, image.extent.height) / referenceSide)
    }

    /// Blur, then grain on top of the blur. Output has the same extent as the input.
    static func render(_ image: CIImage, settings: Settings) -> CIImage {
        let extent = image.extent
        var result = image

        // Blur. Eased so the low end of the slider has fine control.
        let blur = min(max(settings.blur, 0), 1)
        let radius = maxBlurFraction * min(extent.width, extent.height) * CGFloat(pow(blur, 1.5))
        if radius >= 0.5 {
            let filter = CIFilter.gaussianBlur()
            // Clamp so the edges don't fade to transparent, then crop back.
            filter.inputImage = result.clampedToExtent()
            filter.radius = Float(radius)
            result = (filter.outputImage ?? result).cropped(to: extent)
        }

        // Grain.
        let grain = min(max(settings.grain, 0), 1)
        if grain > 0.001, let noise = grainLayer(extent: extent, strength: CGFloat(grain), scale: grainScale(for: image)) {
            let blend = CIFilter.overlayBlendMode()
            blend.inputImage = noise
            blend.backgroundImage = result
            result = (blend.outputImage ?? result).cropped(to: extent)
        }
        return result
    }

    /// Monochrome noise centred on mid-grey, so that overlay-blending it is neutral on average.
    private static func grainLayer(extent: CGRect, strength: CGFloat, scale: CGFloat) -> CIImage? {
        guard var noise = CIFilter.randomGenerator().outputImage else { return nil }
        // The generator randomises alpha too, and the colour matrix below would un-premultiply by it.
        // Compositing over opaque black leaves clean, fully opaque random RGB.
        noise = noise.composited(over: CIImage(color: .black))
        if scale > 1 {
            // Nearest-neighbour keeps the noise strength; interpolating would smooth it out and make
            // the export less grainy than the preview.
            noise = noise.samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let k = strength * 0.55
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = noise.cropped(to: extent)
        // Every channel becomes (red noise * k + 0.5 - 0.5k): same value in R, G and B = monochrome.
        matrix.rVector = CIVector(x: k, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: k, y: 0, z: 0, w: 0)
        matrix.bVector = CIVector(x: k, y: 0, z: 0, w: 0)
        matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let bias = 0.5 - 0.5 * k
        matrix.biasVector = CIVector(x: bias, y: bias, z: bias, w: 1)
        return matrix.outputImage
    }

    static func cgImage(_ image: CIImage) -> CGImage? {
        context.createCGImage(image, from: image.extent)
    }

    /// Encodes as PNG or JPEG depending on `type`.
    static func encode(_ image: CIImage, as type: UTType) -> Data? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        if type.conforms(to: .jpeg) {
            return context.jpegRepresentation(of: image, colorSpace: space,
                                              options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95])
        }
        return context.pngRepresentation(of: image, format: .RGBA8, colorSpace: space)
    }
}
