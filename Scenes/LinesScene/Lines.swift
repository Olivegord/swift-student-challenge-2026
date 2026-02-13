import SwiftUI
import MetalKit

struct FluidShaderView: View {
    var body: some View {
        FluidMetalView().edgesIgnoringSafeArea(.all)
    }
}

struct FluidMetalView: UIViewRepresentable {
    func makeCoordinator() -> Renderer { Renderer(parent: self) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.delegate = context.coordinator
        view.device = context.coordinator.device
        view.framebufferOnly = false
        view.preferredFramesPerSecond = 60
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    class Renderer: NSObject, MTKViewDelegate {
        var parent: FluidMetalView
        var device: MTLDevice!
        var commandQueue: MTLCommandQueue!
        
        // Two Pipelines
        var simulationPipeline: MTLRenderPipelineState! // Physics
        var displayPipeline: MTLRenderPipelineState!    // Visuals
        
        var textureRead: MTLTexture?
        var textureWrite: MTLTexture?
        var startTime = Date()
        var frameCount = 0

        struct Uniforms {
            var time: Float
            var padding: Float = 0
            var resolution: SIMD2<Float>
            var frame: Int32
        }

        init(parent: FluidMetalView) {
            self.parent = parent
            self.device = MTLCreateSystemDefaultDevice()
            self.commandQueue = device.makeCommandQueue()
            super.init()
            setupPipelines()
        }

        func setupPipelines() {
            guard let lib = device.makeDefaultLibrary() else { return }
            
            let vertexFunc = lib.makeFunction(name: "vertex_passthrough")
            let simFragment = lib.makeFunction(name: "fluid_simulation")
            let displayFragment = lib.makeFunction(name: "fluid_display")
            
            // 1. Simulation Pipeline (Physics)
            let simDesc = MTLRenderPipelineDescriptor()
            simDesc.vertexFunction = vertexFunc
            simDesc.fragmentFunction = simFragment
            // CHANGED: Use Float to allow negative numbers (velocity)
            simDesc.colorAttachments[0].pixelFormat = .rgba16Float
            simulationPipeline = try! device.makeRenderPipelineState(descriptor: simDesc)
            
            // 2. Display Pipeline (Visuals)
            let displayDesc = MTLRenderPipelineDescriptor()
            displayDesc.vertexFunction = vertexFunc
            displayDesc.fragmentFunction = displayFragment
            // KEEP: Screen usually expects bgra8Unorm
            displayDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
            displayPipeline = try! device.makeRenderPipelineState(descriptor: displayDesc)
        }
        
        func setupTextures(width: Int, height: Int) {
            guard width > 0, height > 0 else { return }
            // CHANGED: Use rgba16Float here too
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
            desc.usage = [.shaderRead, .renderTarget]
            textureRead = device.makeTexture(descriptor: desc)
            textureWrite = device.makeTexture(descriptor: desc)
        }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            setupTextures(width: Int(size.width), height: Int(size.height))
        }

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue.makeCommandBuffer() else { return }

            let w = Int(view.drawableSize.width)
            let h = Int(view.drawableSize.height)
            
            if textureRead == nil || textureRead?.width != w { setupTextures(width: w, height: h) }
            guard let readTex = textureRead, let writeTex = textureWrite else { return }

            // --- PASS 1: Fluid Physics (Sim -> Buffer) ---
            let simPass = MTLRenderPassDescriptor()
            simPass.colorAttachments[0].texture = writeTex
            simPass.colorAttachments[0].storeAction = .store
            
            guard let simEnc = commandBuffer.makeRenderCommandEncoder(descriptor: simPass) else { return }
            simEnc.setRenderPipelineState(simulationPipeline)
            
            var uniforms = Uniforms(
                time: Float(Date().timeIntervalSince(startTime)),
                resolution: SIMD2<Float>(Float(w), Float(h)),
                frame: Int32(frameCount)
            )
            simEnc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            simEnc.setFragmentTexture(readTex, index: 0)
            simEnc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            simEnc.endEncoding()

            // --- PASS 2: Display (Buffer -> Screen) ---
            // Instead of Blit, we render again using the Display shader
            let displayPass = view.currentRenderPassDescriptor! // Targets the screen
            
            guard let dispEnc = commandBuffer.makeRenderCommandEncoder(descriptor: displayPass) else { return }
            dispEnc.setRenderPipelineState(displayPipeline)
            dispEnc.setFragmentTexture(writeTex, index: 0) // Read the physics we just calculated
            dispEnc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            dispEnc.endEncoding()

            // --- Swap & Commit ---
            textureRead = writeTex
            textureWrite = readTex
            frameCount += 1
            
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}


#Preview {
    FluidShaderView()
}
