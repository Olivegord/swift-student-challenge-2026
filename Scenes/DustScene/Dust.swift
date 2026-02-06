import SwiftUI

struct DustShaderView: View {
    @State private var start = Date()

    // Build once (or rebuild only when text changes)
    private let sdfImage: Image = {
        let cg = TextSDF.makeCGImage(text: "Hawk tuah man super duper").cgImage
        return Image(decorative: cg, scale: 1, orientation: .up)
    }()

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { timeline in
                let elapsed = timeline.date.timeIntervalSince(start)
                let size = proxy.size

                Rectangle()
                    .fill(.white)
                    .frame(width: size.width, height: size.height)
                    .ignoresSafeArea()
                    .colorEffect(
                        ShaderLibrary.dust(
                            .float2(Float(size.width), Float(size.height)),
                            .float(Float(elapsed)),
                            .image(sdfImage) // ✅ pass SDF texture
                        )
                    )
                    .colorEffect(
                        ShaderLibrary.invert(
                            .float2(Float(size.width), Float(size.height)),
                            .float(Float(elapsed))
                           // ✅ pass SDF texture
                        )
                    )
                
                   
            }
            
        }
    }
}

#Preview { DustShaderView() }
