#if os(macOS) && canImport(Metal)
    public import Foundation
    internal import IOSurface
    internal import Metal

    /// Zero-copy heterogeneous **Apple GPU -> shared `IOSurface` -> Apple Neural Engine** pipeline.
    ///
    /// Wraps a single page-aligned, 64-byte-strided `IOSurface` simultaneously as:
    /// - a zero-copy `MTLBuffer` (`makeBuffer(bytesNoCopy: IOSurfaceGetBaseAddress(surf), ...)`) for Stage 1 GPU, and
    /// - an `_ANEIOSurfaceObject` input surface for Stage 2 ANE (`ANELiveRunner.evaluateOnSurfaces`),
    /// eliminating all CPU-side intermediate copies between GPU and ANE.
    public enum HeterogeneousPipeline {
        public struct StageReport: Sendable, Equatable {
            public let gpuOutput: [Float]
            public let aneOutput: [Float]
            public let sharedSurfaceBytes: Int
            public let zeroCopyVerified: Bool
        }

        /// Runs a Metal GPU compute kernel (`gpuMetallib`, writing FP16 directly into a shared
        /// `IOSurface`-backed `MTLBuffer`), waits on GPU completion, then immediately feeds that
        /// exact `IOSurface` (0 bytes copied on CPU!) into the Apple Neural Engine MIL program.
        public static func runGPUtoANEZeroCopy(
            gpuMetallib: Data,
            gpuKernelName: String,
            aneMILText: String,
            aneWeights: Data = Data(),
            shape: [Int],
            initialInput: [Float],
            scale: Float = 1.0
        ) throws(MetalEmitError) -> StageReport {
            guard let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else {
                throw MetalEmitError("no Metal GPU available for heterogeneous pipeline")
            }
            guard shape.count == 4, shape[0] == 1, shape[2] == 1, shape[1] > 0, shape[3] > 0 else {
                throw MetalEmitError("heterogeneous pipeline requires 4D NCHW shape [1, C, 1, S]")
            }
            let (inSurf, inBytes, _) = try ANELiveRunner.makeAlignedSurface(shape: shape)
            let (sharedSurf, sharedBytes, _) = try ANELiveRunner.makeAlignedSurface(shape: shape)
            let (outSurf, _, _) = try ANELiveRunner.makeAlignedSurface(shape: shape)
            ANELiveRunner.writeFP16(initialInput, shape: shape, to: inSurf)

            // Zero-copy Metal buffers pointing directly at the physical IOSurface backing pages!
            guard
                let inBuf = dev.makeBuffer(
                    bytesNoCopy: IOSurfaceGetBaseAddress(inSurf),
                    length: inBytes,
                    options: .storageModeShared,
                    deallocator: nil
                ),
                let sharedBuf = dev.makeBuffer(
                    bytesNoCopy: IOSurfaceGetBaseAddress(sharedSurf),
                    length: sharedBytes,
                    options: .storageModeShared,
                    deallocator: nil
                )
            else {
                throw MetalEmitError("failed to wrap IOSurface pages as zero-copy MTLBuffer")
            }

            let zeroCopyPtrMatch = (sharedBuf.contents() == IOSurfaceGetBaseAddress(sharedSurf))
            let dd = gpuMetallib.withUnsafeBytes { DispatchData(bytes: $0) }
            let pipe: any MTLComputePipelineState
            do {
                let lib = try dev.makeLibrary(data: dd)
                guard let fn = lib.makeFunction(name: gpuKernelName) else {
                    throw MetalEmitError("GPU kernel '\(gpuKernelName)' not found in metallib")
                }
                pipe = try dev.makeComputePipelineState(function: fn)
            } catch let err as MetalEmitError {
                throw err
            } catch {
                throw MetalEmitError("failed to compile GPU stage pipeline: \(error)")
            }

            guard let cb = queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else {
                throw MetalEmitError("failed to create Metal command encoder")
            }
            var s = scale
            let totalElems = shape[1] * (((shape[3] + 31) / 32) * 32)
            enc.setComputePipelineState(pipe)
            enc.setBuffer(inBuf, offset: 0, index: 0)
            enc.setBuffer(sharedBuf, offset: 0, index: 1)
            enc.setBytes(&s, length: 4, index: 2)
            enc.dispatchThreads(
                MTLSize(width: totalElems, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: min(totalElems, 256), height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()

            let gpuOut = ANELiveRunner.readFP16(from: sharedSurf, shape: shape)

            // Stage 2: Feed `sharedSurf` directly into physical ANE with ZERO CPU copy!
            try ANELiveRunner.evaluateOnSurfaces(
                milText: aneMILText,
                weights: aneWeights,
                inputSurfaces: [sharedSurf],
                outputSurface: outSurf
            )
            let aneOut = ANELiveRunner.readFP16(from: outSurf, shape: shape)

            return StageReport(
                gpuOutput: gpuOut,
                aneOutput: aneOut,
                sharedSurfaceBytes: sharedBytes,
                zeroCopyVerified: zeroCopyPtrMatch
            )
        }
    }
#endif
