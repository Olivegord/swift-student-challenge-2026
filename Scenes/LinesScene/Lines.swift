import SwiftUI

struct LinesShaderView: View {
    @State private var start = Date()

    // Build once (or rebuild only when text changes)
    private let sdfImage: Image = {
        let cg = TextSDF.makeCGImage(text: "abcdefghijklmnop").cgImage
        return Image(decorative: cg, scale: 1, orientation: .up)
    }()

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { timeline in
                let elapsed = timeline.date.timeIntervalSince(start)

                Rectangle()
                    .fill(.white)
                    .colorEffect(
                        ShaderLibrary.lines(
                            .float2(proxy.size.width, proxy.size.height),
                            .float(Float(elapsed)),
                            .image(sdfImage) // ✅ pass SDF texture
                        )
                    )
                  
            }
        }
        .padding(.horizontal)

    }
}

#Preview { LinesShaderView() }
