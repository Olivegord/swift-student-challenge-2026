import SwiftUI

struct AutomataShaderView: View {
    @State private var start = Date()

    // Build once (or rebuild only when text changes)
    private let sdfImage: Image = {
        let cg = TextSDF.makeCGImage(text: "lorum ipsum opus").cgImage
        return Image(decorative: cg, scale: 1, orientation: .up)
    }()

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { timeline in
                let elapsed = timeline.date.timeIntervalSince(start)

                Rectangle()
                    .fill(.white)
                    .colorEffect(
                        ShaderLibrary.automata(
                            .float2(proxy.size.width, proxy.size.height),
                            .float(Float(elapsed)),
                            .image(sdfImage) // ✅ pass SDF texture
                        )
                    )
                    .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal)
    }
}

#Preview { AutomataShaderView() }
