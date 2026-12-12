#if os(macOS)
    internal import Darwin
    internal import Metal

    /// Result of an Apple Silicon Unified Memory Metal compute dispatch.
    public struct MetalDispatchStats: Sendable, Equatable {
        public let deviceName: String
        public let elementCount: Int
        public let alignedBytes: Int
        public let threadgroups: Int
        public let elapsedSeconds: Double
        public let bandwidthGBs: Double
    }

    /// Apple Silicon Metal GPU compute runtime for `al.std.gpu` using zero-copy `storageModeShared`
    /// Unified Memory buffers aligned to 16 KiB Apple Silicon pages.
    public enum AlMetalGPU {
        private static let shaderSource = """
            #include <metal_stdlib>
            using namespace metal;

            kernel void vec_add_u32(
                device const uint *a [[buffer(0)]],
                device const uint *b [[buffer(1)]],
                device uint *out     [[buffer(2)]],
                constant uint &count [[buffer(3)]],
                uint tid [[thread_position_in_grid]]
            ) {
                if (tid < count) {
                    out[tid] = a[tid] + b[tid];
                }
            }
            """

        /// Executes `vec_add_u32` on the Apple Silicon GPU over `count` elements in Unified Memory,
        /// using `al.std.gpu.metal`-proven 16 KiB alignment and threadgroup geometry.
        public static func runVecAddU32(
            count: Int,
            threadsPerGroup: Int = 256,
            iterations: Int = 16
        ) throws(AlRuntimeError) -> (stats: MetalDispatchStats, sampleOut0: UInt32, sampleOutLast: UInt32) {
            guard let device = MTLCreateSystemDefaultDevice(),
                let queue = device.makeCommandQueue()
            else {
                throw AlRuntimeError("no Metal GPU device available")
            }

            let library: any MTLLibrary
            let pipeline: any MTLComputePipelineState
            do {
                library = try device.makeLibrary(source: shaderSource, options: nil)
                guard let fn = library.makeFunction(name: "vec_add_u32") else {
                    throw AlRuntimeError("missing vec_add_u32 Metal kernel")
                }
                pipeline = try device.makeComputePipelineState(function: fn)
            } catch let err as AlRuntimeError {
                throw err
            } catch {
                throw AlRuntimeError("Metal compilation failed: \(error)")
            }

            let rawBytes = count * MemoryLayout<UInt32>.stride
            let alignedBytes = (rawBytes + 16_383) & ~16_383
            guard let bufA = device.makeBuffer(length: alignedBytes, options: .storageModeShared),
                let bufB = device.makeBuffer(length: alignedBytes, options: .storageModeShared),
                let bufOut = device.makeBuffer(length: alignedBytes, options: .storageModeShared)
            else {
                throw AlRuntimeError("failed allocating Unified Memory Metal buffers")
            }

            // Initialize directly in Unified Memory (zero CPU->GPU copy!)
            let ptrA = bufA.contents().bindMemory(to: UInt32.self, capacity: count)
            let ptrB = bufB.contents().bindMemory(to: UInt32.self, capacity: count)
            for idx in 0 ..< count {
                ptrA[idx] = UInt32(truncatingIfNeeded: idx)
                ptrB[idx] = UInt32(truncatingIfNeeded: idx * 2 + 1)
            }

            let groups = count == 0 ? 0 : ((count - 1) / threadsPerGroup) + 1
            var countU32 = UInt32(count)

            // Warmup + timed batch
            let start = nowSeconds()
            for _ in 0 ..< iterations {
                guard let cmd = queue.makeCommandBuffer(),
                    let enc = cmd.makeComputeCommandEncoder()
                else {
                    throw AlRuntimeError("failed creating Metal command encoder")
                }
                enc.setComputePipelineState(pipeline)
                enc.setBuffer(bufA, offset: 0, index: 0)
                enc.setBuffer(bufB, offset: 0, index: 1)
                enc.setBuffer(bufOut, offset: 0, index: 2)
                enc.setBytes(&countU32, length: MemoryLayout<UInt32>.stride, index: 3)
                enc.dispatchThreadgroups(
                    MTLSize(width: groups, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: threadsPerGroup, height: 1, depth: 1)
                )
                enc.endEncoding()
                cmd.commit()
                cmd.waitUntilCompleted()
            }
            let elapsed = max(nowSeconds() - start, 1e-9)

            let ptrOut = bufOut.contents().bindMemory(to: UInt32.self, capacity: count)
            let totalMovedGB = Double(rawBytes * 3 * iterations) / 1e9
            let stats = MetalDispatchStats(
                deviceName: device.name,
                elementCount: count,
                alignedBytes: alignedBytes,
                threadgroups: groups,
                elapsedSeconds: elapsed,
                bandwidthGBs: totalMovedGB / elapsed
            )
            return (stats, ptrOut[0], ptrOut[count - 1])
        }

        private static func nowSeconds() -> Double {
            var ts = timespec()
            clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
            return Double(ts.tv_sec) + Double(ts.tv_nsec) * 1e-9
        }
    }
#endif
