import SwiftUI
import MetalKit

private let fluidMeshShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut fluidMeshVertex(uint vid [[vertex_id]]) {
    float2 pos[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    VertexOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = pos[vid] * 0.5 + 0.5;
    return out;
}

fragment float4 fluidMeshFragment(VertexOut in [[stage_in]], constant float &time [[buffer(0)]]) {
    float2 uv = in.uv;
    float t = time * 0.35;

    float2 p1 = float2(0.28 + 0.18 * sin(t * 0.9), 0.35 + 0.16 * cos(t * 0.7));
    float2 p2 = float2(0.72 + 0.16 * cos(t * 0.8), 0.65 + 0.18 * sin(t * 1.1));
    float2 p3 = float2(0.50 + 0.22 * sin(t * 0.5 + 1.5), 0.25 + 0.15 * cos(t * 0.6));

    float d1 = exp(-3.4 * length(uv - p1));
    float d2 = exp(-3.2 * length(uv - p2));
    float d3 = exp(-3.8 * length(uv - p3));

    float3 base = float3(0.035, 0.045, 0.11);
    float3 hydroBlue = float3(0.11, 0.38, 0.82);
    float3 deepIndigo = float3(0.26, 0.18, 0.68);
    float3 cyanGlow = float3(0.08, 0.62, 0.78);

    float3 col = base + hydroBlue * d1 * 0.68 + deepIndigo * d2 * 0.58 + cyanGlow * d3 * 0.42;
    return float4(col, 0.92);
}
"""

final class FluidMeshRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipelineState: MTLRenderPipelineState?
    private var startTime = CACurrentMediaTime()

    init?(mtkView: MTKView) {
        guard let dev = mtkView.device ?? MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue() else {
            return nil
        }
        self.device = dev
        self.commandQueue = queue
        super.init()

        mtkView.device = dev
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0.04, green: 0.05, blue: 0.12, alpha: 1.0)
        mtkView.preferredFramesPerSecond = 24

        do {
            let lib = try dev.makeLibrary(source: fluidMeshShaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "fluidMeshVertex")
            desc.fragmentFunction = lib.makeFunction(name: "fluidMeshFragment")
            desc.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat
            self.pipelineState = try dev.makeRenderPipelineState(descriptor: desc)
        } catch {
            self.pipelineState = nil
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard !view.isPaused,
              view.window != nil,
              view.bounds.width > 1,
              view.bounds.height > 1 else {
            return
        }
        autoreleasepool {
            guard let pipelineState = pipelineState,
                  let descriptor = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let cmdBuf = commandQueue.makeCommandBuffer(),
                  let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: descriptor) else {
                return
            }

            var t = Float(CACurrentMediaTime() - startTime)
            encoder.setRenderPipelineState(pipelineState)
            encoder.setFragmentBytes(&t, length: MemoryLayout<Float>.size, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.endEncoding()

            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}

struct MetalFluidMeshView: NSViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        if let renderer = FluidMeshRenderer(mtkView: view) {
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    func updateNSView(_ nsView: MTKView, context: Context) {}

    static func dismantleNSView(_ nsView: MTKView, coordinator: Coordinator) {
        nsView.isPaused = true
        nsView.enableSetNeedsDisplay = true
        nsView.delegate = nil
        nsView.releaseDrawables()
        coordinator.renderer = nil
    }

    final class Coordinator {
        var renderer: FluidMeshRenderer?
    }
}
