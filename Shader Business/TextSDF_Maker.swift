//
//  TextSDF.swift
//  Climb 1
//
//  Minimal utility: SwiftUI Text → CGImage SDF (and optional MTLTexture)
// CREDIT: CHATGPT

import SwiftUI
import CoreImage
import MetalKit

/// Normalized SDF result: single–channel grayscale CGImage where 0..1 maps to distance range and 0.5 ≈ glyph edge.
public struct TextSDF {
    public struct Resource {
        public let cgImage: CGImage
        public let size: CGSize
    }

    /// Core Image context configured for linear, un-managed color so distances aren’t warped by color spaces.
    private static let ciContext = CIContext(options: [
        .workingColorSpace: NSNull(),
        .outputColorSpace: NSNull()
    ])

    /// Combine kernel: signed = clamp(0.5 + (outside - inside) * scale, 0, 1)
    /// Using a CIColorKernel avoids compositing filters that clamp during addition/subtraction.
    private static let combineKernel: CIColorKernel = {
        let src = """
        kernel vec4 signedDistance(sampler outside, sampler inside, float scale, float shift) {
            vec2 d = destCoord();
            float o = sample(outside, d).r;   // outside distance (px)
            float i = sample(inside,  d).r;   // inside distance (px)
            float s = clamp(shift + (o - i) * scale, 0.0, 1.0);
            return vec4(s, s, s, 1.0);
        }
        """
        return CIColorKernel(source: src)!
    }()

    /// Generate a normalized SDF CGImage for the given text.
    /// - Parameters:
    ///   - text: String to render (e.g., "8/10").
    ///   - font: SwiftUI font used for layout.
    ///   - canvasSize: Pixel size of the rasterized text/SDF.
    ///   - maxDistancePx: Half-range, in pixels, that maps to 0..1 around the edge (edge≈0.5). Larger = softer SDF/robust scaling.
    ///   - padding: Extra inset around the glyphs to avoid clipping distances.
    /// - Returns: Resource containing a grayscale CGImage you can upload as a texture.
    @MainActor
    public static func makeCGImage(
        text: String,
        font: Font = .system(size: 196, weight: .bold, design: .default),
        canvasSize: CGSize = .init(width: 512 * 2, height: 256 * 3),
        maxDistancePx: CGFloat = 8,
        padding: CGFloat = 8
    ) -> Resource {
        // 1) Rasterize SwiftUI Text (white on black) → CGImage
        let content = ZStack {
            Color.black
            Text(text)
                .font(font)
                .foregroundStyle(.white)
                .padding(padding)
                .frame(width: canvasSize.width, height: canvasSize.height, alignment: .center)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1.0 // 1 px/pt; raise for supersampling if desired

        guard let baseCG = renderer.cgImage else {
            // Fallback to a 1×1 black pixel so callers don’t crash.
            let cs = CGColorSpaceCreateDeviceGray()
            let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: cs, bitmapInfo: 0)!
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            return Resource(cgImage: ctx.makeImage()!, size: .init(width: 1, height: 1))
        }

        // 2) Distance transforms (outside and inside)
        let ciBase = CIImage(cgImage: baseCG)

        // Outside distance: distance to the nearest white (text) pixel
        guard let distOutside = CIFilter(name: "CIDistanceTransform") else {
            return Resource(cgImage: baseCG, size: canvasSize)
        }
        distOutside.setValue(ciBase, forKey: kCIInputImageKey)
        // Note: Some SDKs expose an optional inputHighQuality key. If available, set true safely.
        if distOutside.inputKeys.contains("inputHighQuality") {
            distOutside.setValue(true, forKey: "inputHighQuality")
        }

        // Inside distance: invert to make inside white, then distance
        guard let invert = CIFilter(name: "CIColorInvert") else {
            return Resource(cgImage: baseCG, size: canvasSize)
        }
        invert.setValue(ciBase, forKey: kCIInputImageKey)
        let inverted = invert.value(forKey: kCIOutputImageKey) as? CIImage ?? ciBase

        guard let distInside = CIFilter(name: "CIDistanceTransform") else {
            return Resource(cgImage: baseCG, size: canvasSize)
        }
        distInside.setValue(inverted, forKey: kCIInputImageKey)
        if distInside.inputKeys.contains("inputHighQuality") {
            distInside.setValue(true, forKey: "inputHighQuality")
        }

        // 3) Signed + normalized SDF in one kernel to avoid intermediate clamping
        let scale = 1.0 / max(1.0, (2.0 * maxDistancePx))
        let shift: CGFloat = 0.5

        guard
            let outsideImg = distOutside.value(forKey: kCIOutputImageKey) as? CIImage,
            let insideImg  = distInside.value(forKey: kCIOutputImageKey) as? CIImage,
            let sdfCI      = combineKernel.apply(
                extent: ciBase.extent,
                arguments: [outsideImg, insideImg, scale, shift]
            )
        else {
            return Resource(cgImage: baseCG, size: canvasSize)
        }

        // 4) CIImage → CGImage (grayscale is fine; color space is unmanaged/linear due to context opts)
        let rect = CGRect(origin: .zero, size: canvasSize)
        guard let outCG = ciContext.createCGImage(sdfCI, from: rect) else {
            return Resource(cgImage: baseCG, size: canvasSize)
        }

        return Resource(cgImage: outCG, size: canvasSize)
    }

    /// Convenience: create an `MTLTexture` (shader-read) from the SDF CGImage.
    public static func makeTexture(device: MTLDevice, from resource: Resource) throws -> MTLTexture {
        let loader = MTKTextureLoader(device: device)
        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: false,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue)
        ]
        return try loader.newTexture(cgImage: resource.cgImage, options: options)
    }
}
