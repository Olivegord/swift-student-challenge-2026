//
//  waveView.swift
//  Climb 1
//
//  Created by Soren Widman on 8/15/25.
//

import SwiftUI




struct TextShaderTest: View {
    
    @State var entropy: Double = 0.0
    @State private var start = Date()

    var body: some View {
        
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.secondary)
                )
            
            GeometryReader { proxy in
                TimelineView(.animation) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(start)
                    Rectangle()
                        .fill(.white)
                        .colorEffect(
                            Self.makeTextShader(size: proxy.size,
                                                amount: Float(entropy),
                                                time: Float(elapsed),
                                                sdf: Image(decorative: TextSDF.makeCGImage(text: "Hello World!").cgImage, scale: 1, orientation: .up))
                        )
                     
                }
            }
            .frame(height: 300)
        }
        .padding(.horizontal)
        
        Spacer()
        
        
    }
    
    private static func makeTextShader(size: CGSize, amount: Float, time: Float, sdf: Image) -> Shader {
        let fn = ShaderFunction(library: .default, name: "textDemo") // must match your Metal function name
        return Shader(
            function: fn,
            arguments: [
                .float2(Float(size.width), Float(size.height)), // maps to `float2 size`
                .image(sdf)
            ]
        )
    }

}

#Preview {
    TextShaderTest()
}
