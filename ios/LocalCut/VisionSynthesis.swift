import AVFoundation
import MetalPerformanceShaders
import Vision

/// One command queue, pipeline, cache and pair of guidance textures per job.
/// Both Vision requests are serial. Reuse their fields across all phases of a gap.
final class VisionSynthesis {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState
    let cache: CVMetalTextureCache
    let blur: MPSImageGaussianBlur
    let guides: [MTLTexture]
    private var fields: [CVPixelBuffer] = []

    init(width: Int, height: Int) throws {
        guard let gpu = MTLCreateSystemDefaultDevice() else {
            throw NativeExecutionFailure.rejected(component: "Metal", operation: "MTLCreateSystemDefaultDevice()",
                stage: "processor setup", result: "returned nil; Metal does not provide NSError")
        }
        guard MPSSupportsMTLDevice(gpu) else {
            throw NativeExecutionFailure.rejected(component: "Metal Performance Shaders", operation: "MPSSupportsMTLDevice(device)",
                stage: "processor setup", result: "returned false; MPS support query does not provide NSError",
                requested: ["device": gpu.name])
        }
        guard let q = gpu.makeCommandQueue() else {
            throw NativeExecutionFailure.rejected(component: "Metal", operation: "makeCommandQueue()",
                stage: "processor setup", result: "returned nil; Metal does not provide NSError",
                requested: ["device": gpu.name])
        }
        let revisions = VNGenerateOpticalFlowRequest.supportedRevisions
        guard !revisions.isEmpty else {
            throw NativeExecutionFailure.rejected(component: "Vision", operation: "VNGenerateOpticalFlowRequest.supportedRevisions",
                stage: "processor setup", result: "returned an empty revision list",
                requested: ["width": String(width), "height": String(height)])
        }
        var textures: CVMetalTextureCache?
        let cacheStatus = CVMetalTextureCacheCreate(nil,nil,gpu,nil,&textures)
        guard cacheStatus == kCVReturnSuccess, let textures else {
            throw NativeExecutionFailure.rejected(component: "Core Video / Metal", operation: "CVMetalTextureCacheCreate",
                stage: "processor setup", result: "returned CVReturn \(cacheStatus)",
                requested: ["width": String(width), "height": String(height), "device": gpu.name])
        }
        let library: MTLLibrary
        do { library = try gpu.makeLibrary(source: Self.source, options: nil) }
        catch { throw NativeExecutionFailure.failed(component: "Metal", operation: "makeLibrary(source:options:)",
            stage: "processor setup", error: error, requested: ["device": gpu.name]) }
        guard let function = library.makeFunction(name:"warp") else {
            throw NativeExecutionFailure.rejected(component: "Metal", operation: "makeFunction(name:)",
                stage: "processor setup", result: "returned nil for function warp", requested: ["device": gpu.name])
        }
        let compute: MTLComputePipelineState
        do { compute = try gpu.makeComputePipelineState(function: function) }
        catch { throw NativeExecutionFailure.failed(component: "Metal", operation: "makeComputePipelineState(function:)",
            stage: "processor setup", error: error, requested: ["device": gpu.name]) }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width:width, height:height, mipmapped:false)
        desc.usage = [.shaderRead,.shaderWrite]
        desc.storageMode = .private
        guard let a = gpu.makeTexture(descriptor: desc), let b = gpu.makeTexture(descriptor: desc) else {
            throw NativeExecutionFailure.rejected(component: "Metal", operation: "makeTexture(descriptor:)",
                stage: "processor setup", result: "returned nil for motion guidance texture allocation",
                requested: ["pixelFormat": "r16Float", "width": String(width), "height": String(height), "device": gpu.name])
        }
        device = gpu
        queue = q
        cache = textures
        pipeline = compute
        guides = [a,b]
        blur = MPSImageGaussianBlur(device:gpu, sigma:1.2)
        blur.edgeMode = .clamp
    }

    func resetPair() { fields.removeAll(keepingCapacity: true) }

    private func flow(_ a: CVPixelBuffer, _ b: CVPixelBuffer) throws -> CVPixelBuffer {
        try Task.checkCancellation()
        return try autoreleasepool {
            let request = VNGenerateOpticalFlowRequest(targetedCVPixelBuffer:b)
            request.computationAccuracy = .high
            request.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
            do { try VNImageRequestHandler(cvPixelBuffer:a, options:[:]).perform([request]) }
            catch { throw NativeExecutionFailure.failed(component: "Vision", operation: "VNImageRequestHandler.perform(opticalFlow)",
                stage: "optical-flow analysis", error: error,
                requested: ["revision": String(request.revision), "pixelFormat": NativeInspection.fourCC(CVPixelBufferGetPixelFormatType(a)),
                            "width": String(CVPixelBufferGetWidth(a)), "height": String(CVPixelBufferGetHeight(a))]) }
            guard let image = request.results?.first?.pixelBuffer,
                  CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_TwoComponent32Float,
                  CVPixelBufferGetWidth(image) == CVPixelBufferGetWidth(a),
                  CVPixelBufferGetHeight(image) == CVPixelBufferGetHeight(a) else {
                throw NativeExecutionFailure.rejected(component: "Vision", operation: "optical-flow result inspection",
                    stage: "optical-flow analysis", result: "result pixel buffer was absent or did not match requested RG32F geometry",
                    requested: ["pixelFormat": "rg32f", "width": String(CVPixelBufferGetWidth(a)), "height": String(CVPixelBufferGetHeight(a))])
            }
            return image
        }
    }

    func apply(_ a: CVPixelBuffer, _ b: CVPixelBuffer, _ out: CVPixelBuffer, phase: Float) async throws {
        let fresh = fields.isEmpty
        if fresh { fields = [try flow(a,b), try flow(b,a)] }
        try Task.checkCancellation()
        var retained = [CVMetalTexture]()
        func texture(_ image: CVPixelBuffer, _ format: MTLPixelFormat, _ plane: Int = 0) throws -> MTLTexture {
            let planar = CVPixelBufferIsPlanar(image)
            let w = planar ? CVPixelBufferGetWidthOfPlane(image, plane) : CVPixelBufferGetWidth(image)
            let h = planar ? CVPixelBufferGetHeightOfPlane(image, plane) : CVPixelBufferGetHeight(image)
            var temp: CVMetalTexture?
            let status = CVMetalTextureCacheCreateTextureFromImage(nil,cache,image,nil,format,w,h,plane,&temp)
            guard status == kCVReturnSuccess, let temp, let result = CVMetalTextureGetTexture(temp) else {
                throw NativeExecutionFailure.rejected(component: "Core Video / Metal", operation: "CVMetalTextureCacheCreateTextureFromImage",
                    stage: "frame synthesis", result: "returned CVReturn \(status) or no MTLTexture",
                    requested: ["pixelFormat": String(describing: format), "width": String(w), "height": String(h), "plane": String(plane)])
            }
            retained.append(temp)
            return result
        }
        guard let cmd = queue.makeCommandBuffer() else {
            throw NativeExecutionFailure.rejected(component: "Metal", operation: "makeCommandBuffer()",
                stage: "frame synthesis", result: "returned nil; Metal does not provide NSError",
                requested: ["device": device.name])
        }
        if fresh {
            for (i, frame) in [a,b].enumerated() {
                blur.encode(commandBuffer:cmd, sourceTexture:try texture(frame,.r8Unorm), destinationTexture:guides[i])
            }
        }
        let f = try texture(fields[0],.rg32Float), r = try texture(fields[1],.rg32Float)
        for plane in 0...1 {
            let fmt: MTLPixelFormat = plane == 0 ? .r8Unorm : .rg8Unorm
            let left = try texture(a,fmt,plane), right = try texture(b,fmt,plane), dest = try texture(out,fmt,plane)
            guard let encoder = cmd.makeComputeCommandEncoder() else {
                throw NativeExecutionFailure.rejected(component: "Metal", operation: "makeComputeCommandEncoder()",
                    stage: "frame synthesis", result: "returned nil; Metal does not provide NSError",
                    requested: ["device": device.name, "phase": String(phase)])
            }
            encoder.setComputePipelineState(pipeline)
            for (i,tex) in [left,right,f,r,guides[0],guides[1],dest].enumerated() { encoder.setTexture(tex,index:i) }
            var t = phase
            encoder.setBytes(&t,length:MemoryLayout<Float>.size,index:0)
            encoder.dispatchThreads(MTLSize(width:dest.width,height:dest.height,depth:1), threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
            encoder.endEncoding()
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
            cmd.addCompletedHandler { _ in done.resume() }
            cmd.commit()
        }
        withExtendedLifetime(retained) {}
        try Task.checkCancellation()
        guard cmd.status == .completed else {
            if let error = cmd.error { throw NativeExecutionFailure.failed(component: "Metal", operation: "MTLCommandBuffer completion", stage: "frame synthesis", error: error, requested: ["phase": String(phase), "device": device.name]) }
            throw NativeExecutionFailure.rejected(component: "Metal", operation: "MTLCommandBuffer completion",
                stage: "frame synthesis", result: "ended with status \(cmd.status.rawValue); MTLCommandBuffer.error is nil",
                requested: ["phase": String(phase), "device": device.name])
        }
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void warp(texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]],
                     texture2d<float> forward [[texture(2)]], texture2d<float> backward [[texture(3)]],
                     texture2d<float> g0 [[texture(4)]], texture2d<float> g1 [[texture(5)]],
                     texture2d<float,access::write> output [[texture(6)]],
                     constant float &t [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = (float2(gid)+0.5f)/float2(output.get_width(),output.get_height());
        float2 size = float2(forward.get_width(),forward.get_height());
        float2 f = forward.sample(s,uv).xy, r = backward.sample(s,uv).xy;
        float2 p = uv-t*f/size, q = uv-(1.0f-t)*r/size;
        float2 vf = forward.sample(s,p).xy, vr = backward.sample(s,q).xy;
        float residual = abs(g0.sample(s,p).x-g1.sample(s,q).x);
        float consistency = length(vf+vr)/(1.5f+0.06f*length(vf));
        bool visible = all(p>=0.0f) && all(q>=0.0f) && all(p<=1.0f) && all(q<=1.0f);
        float4 nearest = t<0.5f ? a.sample(s,uv) : b.sample(s,uv);
        float4 value = nearest;
        if (visible && consistency<1.0f && residual<0.14f) {
            float weight = saturate(1.5f-consistency-5.0f*residual);
            value = mix(nearest,mix(a.sample(s,p),b.sample(s,q),t),weight);
        }
        output.write(value,gid);
    }
    """
}
