internal import AlIR

#if os(macOS) && canImport(Metal)
    internal import Darwin
    public import Foundation
    internal import IOSurface
    internal import Metal
    internal import ObjectiveC

    extension HeterogeneousPipeline {
        public struct SharedEventReport: Sendable, Equatable {
            public let gpuOutput: [Float]
            public let aneOutput: [Float]
            public let sharedSurfaceBytes: Int
            public let signaledEventValue: UInt64
            public let machPortEventBridged: Bool
            public let zeroCopyVerified: Bool
        }

        public struct SplitGEMMReport: Sendable, Equatable {
            public let output: [Float]
            public let gpuRows: Int
            public let aneRows: Int
            public let concurrentRan: Bool
        }

        /// Non-blocking `MTLSharedEvent`-fenced GPU -> shared `IOSurface` -> ANE pipeline.
        ///
        /// Stage 1 commits the GPU command buffer with `encodeSignalEvent(event, value: 1)` without
        /// calling `waitUntilCompleted()`. Stage 2 fires on the hardware `MTLSharedEventListener`
        /// signal and executes ANE directly on the zero-copy `IOSurface` pages.
        public static func runGPUtoANESharedEvent(
            gpuMetallib: Data,
            gpuKernelName: String,
            aneMILText: String,
            aneWeights: Data = Data(),
            shape: [Int],
            initialInput: [Float],
            scale: Float = 1.0
        ) throws(MetalEmitError) -> SharedEventReport {
            guard let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else {
                throw MetalEmitError("no Metal GPU available")
            }
            guard let sharedEvent = dev.makeSharedEvent() else {
                throw MetalEmitError("MTLDevice.makeSharedEvent() unavailable")
            }
            let machBridged = probeMachPortSharedEvent(device: dev)
            let (inSurf, inBytes, _) = try ANELiveRunner.makeAlignedSurface(shape: shape)
            let (sharedSurf, sharedBytes, _) = try ANELiveRunner.makeAlignedSurface(shape: shape)
            let (outSurf, _, _) = try ANELiveRunner.makeAlignedSurface(shape: shape)
            ANELiveRunner.writeFP16(initialInput, shape: shape, to: inSurf)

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
            let zeroCopyOK = (sharedBuf.contents() == IOSurfaceGetBaseAddress(sharedSurf))
            let pipe = try makePipeline(device: dev, metallib: gpuMetallib, kernelName: gpuKernelName)

            let listenerQueue = DispatchQueue(label: "al.heterogeneous.sharedevent")
            let listener = MTLSharedEventListener(dispatchQueue: listenerQueue)
            let doneSem = DispatchSemaphore(value: 0)
            let errBox = ErrorBox()
            let lockedShared = SurfaceBox(sharedSurf)
            let lockedOut = SurfaceBox(outSurf)

            sharedEvent.notify(listener, atValue: 1) { _, _ in
                do {
                    try ANELiveRunner.evaluateOnSurfaces(
                        milText: aneMILText,
                        weights: aneWeights,
                        inputSurfaces: [lockedShared.surface],
                        outputSurface: lockedOut.surface
                    )
                } catch {
                    errBox.set(error)
                }
                doneSem.signal()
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
            cb.encodeSignalEvent(sharedEvent, value: 1)
            cb.commit()

            guard doneSem.wait(timeout: .now() + .seconds(30)) == .success else {
                throw MetalEmitError("MTLSharedEvent GPU->ANE handoff timed out")
            }
            if let err = errBox.get() { throw err }

            return SharedEventReport(
                gpuOutput: ANELiveRunner.readFP16(from: sharedSurf, shape: shape),
                aneOutput: ANELiveRunner.readFP16(from: outSurf, shape: shape),
                sharedSurfaceBytes: sharedBytes,
                signaledEventValue: sharedEvent.signaledValue,
                machPortEventBridged: machBridged,
                zeroCopyVerified: zeroCopyOK
            )
        }

        /// Executes `C[M×N] = A[M×K] × B[K×N]` concurrently across **Apple GPU** (top `gpuRows` via
        /// zero-MSL `64×64` direct AIR GEMM) and **Apple Neural Engine** (bottom `M - gpuRows` via
        /// packed FP16 `ANEWeightsBlob` `conv 1×1`), merging into one unified `M × N` result.
        /// Requires `gpuRows >= 64 && gpuRows % 64 == 0`, `aneRows >= 32 && aneRows % 32 == 0`,
        /// `N >= 64 && N % 64 == 0`, and `K >= 32 && K % 32 == 0`.
        public static func runConcurrentSplitGEMM(
            a: [Float],
            b: [Float],
            m: Int,
            n: Int,
            k: Int,
            gpuRows: Int
        ) throws(MetalEmitError) -> SplitGEMMReport {
            let aneRows = m - gpuRows
            guard gpuRows >= 64, gpuRows % 64 == 0, aneRows >= 32, aneRows % 32 == 0,
                n >= 64, n % 64 == 0, k >= 32, k % 32 == 0
            else {
                throw MetalEmitError("split GEMM requires gpuRows%64==0, aneRows%32==0, N%64==0, K%32==0")
            }
            guard a.count == m * k, b.count == k * n else {
                throw MetalEmitError("split GEMM input buffer sizes do not match M×K / K×N")
            }

            let gpuAIR = AlIRCodegen.buildDirectAIRBlockedGEMM64x64(
                name: "al_split_gpu_gemm",
                epilogue: [],
                platform: .macOS,
                osVersion: (27, 2)
            )
            let gpuArt = AlIRCodegen.DirectAIRContractionArtifact(
                airIR: gpuAIR,
                kernelName: "al_split_gpu_gemm",
                usesMetal4NeuralAccelerator: false,
                usesBlockedTGStaging: true,
                usesPredicatedTails: false,
                usesQuantizedW8A16: false,
                usesInRegisterEpilogue: false,
                fusedEpilogueCount: 0
            )
            let (gpuLib, _) = try AlIRCodegen.compileDirectAIRContraction(gpuArt, arch: "m3")
            let (aneMIL, aneWeights) = buildANEConv1x1FP16(bRowMajor: b, k: k, n: n, spatial: aneRows)
            let aneInput = transposeSliceForANE(a: a, rowOffset: gpuRows, rows: aneRows, k: k)

            let (gpuRes, aneRes) = try executeGPUAndANEConcurrently(
                gpuSlice: GPUSliceJob(
                    metallib: gpuLib,
                    kernelName: "al_split_gpu_gemm",
                    a: Array(a[0 ..< (gpuRows * k)]),
                    b: b,
                    m: gpuRows,
                    n: n,
                    k: k
                ),
                aneMIL: aneMIL,
                aneWeights: aneWeights,
                aneShape: [1, k, 1, aneRows],
                aneInput: aneInput
            )
            var merged = [Float](repeating: 0, count: m * n)
            for idx in 0 ..< min(gpuRes.count, gpuRows * n) { merged[idx] = gpuRes[idx] }
            for r in 0 ..< aneRows {
                for col in 0 ..< n { merged[(gpuRows + r) * n + col] = aneRes[col * aneRows + r] }
            }
            return SplitGEMMReport(output: merged, gpuRows: gpuRows, aneRows: aneRows, concurrentRan: true)
        }

        private struct GPUSliceJob: Sendable {
            let metallib: Data
            let kernelName: String
            let a: [Float]
            let b: [Float]
            let m: Int
            let n: Int
            let k: Int
        }

        private static func transposeSliceForANE(a: [Float], rowOffset: Int, rows: Int, k: Int) -> [Float] {
            var out = [Float](repeating: 0, count: k * rows)
            for r in 0 ..< rows {
                for kk in 0 ..< k { out[kk * rows + r] = a[(rowOffset + r) * k + kk] }
            }
            return out
        }

        private static func executeGPUAndANEConcurrently(
            gpuSlice: GPUSliceJob,
            aneMIL: String,
            aneWeights: Data,
            aneShape: [Int],
            aneInput: [Float]
        ) throws(MetalEmitError) -> (gpu: [Float], ane: [Float]) {
            let group = DispatchGroup()
            let gpuBox = FloatArrayBox()
            let aneBox = FloatArrayBox()
            let errBox = ErrorBox()

            group.enter()
            DispatchQueue.global(qos: .userInitiated)
                .async {
                    defer { group.leave() }
                    do { gpuBox.set(try runGPUSlice(gpuSlice)) } catch { errBox.set(error) }
                }
            group.enter()
            DispatchQueue.global(qos: .userInitiated)
                .async {
                    defer { group.leave() }
                    do {
                        aneBox.set(
                            try ANELiveRunner.evaluateFP16(
                                milText: aneMIL,
                                weights: aneWeights,
                                shape: aneShape,
                                inputs: [aneInput]
                            )
                        )
                    } catch { errBox.set(error) }
                }
            group.wait()
            if let err = errBox.get() { throw err }
            return (gpuBox.get(), aneBox.get())
        }

        // MARK: - Private Helpers

        private final class ErrorBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value: MetalEmitError?
            func set(_ e: any Error) {
                let err = (e as? MetalEmitError) ?? MetalEmitError("\(e)")
                lock.lock()
                if value == nil { value = err }
                lock.unlock()
            }
            func get() -> MetalEmitError? {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }

        private final class FloatArrayBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value: [Float] = []
            func set(_ v: [Float]) {
                lock.lock()
                value = v
                lock.unlock()
            }
            func get() -> [Float] {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }

        private struct SurfaceBox: @unchecked Sendable {
            let surface: IOSurfaceRef
            init(_ s: IOSurfaceRef) { surface = s }
        }

        private static func makePipeline(
            device: any MTLDevice,
            metallib: Data,
            kernelName: String
        ) throws(MetalEmitError) -> any MTLComputePipelineState {
            let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
            do {
                let lib = try device.makeLibrary(data: dd)
                guard let fn = lib.makeFunction(name: kernelName) else {
                    throw MetalEmitError("GPU kernel '\(kernelName)' not found")
                }
                return try device.makeComputePipelineState(function: fn)
            } catch let err as MetalEmitError {
                throw err
            } catch {
                throw MetalEmitError("pipeline creation failed: \(error)")
            }
        }

        private static func probeMachPortSharedEvent(device: any MTLDevice) -> Bool {
            guard
                let ioCls = objc_getClass("IOSurfaceSharedEvent"),
                let devObj = device as? NSObject,
                devObj.responds(to: NSSelectorFromString("newSharedEventWithMachPort:"))
            else { return false }
            let msgSend = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend")!
            typealias NewFn = @convention(c) (UnsafeRawPointer, Selector) -> Unmanaged<AnyObject>?
            typealias PortFn = @convention(c) (UnsafeRawPointer, Selector) -> UInt32
            let newFn = unsafeBitCast(msgSend, to: NewFn.self)
            let portFn = unsafeBitCast(msgSend, to: PortFn.self)
            let clsPtr = unsafeBitCast(ioCls as AnyObject, to: UnsafeRawPointer.self)
            guard let ev = newFn(clsPtr, NSSelectorFromString("new"))?.takeRetainedValue() else {
                return false
            }
            return portFn(Unmanaged.passUnretained(ev).toOpaque(), NSSelectorFromString("eventPort")) != 0
        }

        private static func runGPUSlice(_ job: GPUSliceJob) throws(MetalEmitError) -> [Float] {
            guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else {
                throw MetalEmitError("no Metal GPU")
            }
            let pipe = try makePipeline(device: dev, metallib: job.metallib, kernelName: job.kernelName)
            let aHalf = job.a.map { Float16($0) }
            let bHalf = job.b.map { Float16($0) }
            guard
                let ba = dev.makeBuffer(bytes: aHalf, length: aHalf.count * 2, options: .storageModeShared),
                let bb = dev.makeBuffer(bytes: bHalf, length: bHalf.count * 2, options: .storageModeShared),
                let bc = dev.makeBuffer(length: job.m * job.n * 4, options: .storageModeShared),
                let cb = q.makeCommandBuffer(),
                let enc = cb.makeComputeCommandEncoder()
            else { throw MetalEmitError("failed to allocate GPU split-GEMM buffers") }
            var dims: [UInt32] = [UInt32(job.m), UInt32(job.n), UInt32(job.k), 0]
            enc.setComputePipelineState(pipe)
            enc.setBuffer(ba, offset: 0, index: 0)
            enc.setBuffer(bb, offset: 0, index: 1)
            enc.setBuffer(bc, offset: 0, index: 2)
            enc.setBytes(&dims, length: 16, index: 3)
            enc.dispatchThreadgroups(
                MTLSize(width: job.n / 64, height: job.m / 64, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            return Array(
                UnsafeBufferPointer(
                    start: bc.contents().bindMemory(to: Float.self, capacity: job.m * job.n),
                    count: job.m * job.n
                )
            )
        }

        private static func buildANEConv1x1FP16(
            bRowMajor: [Float],
            k: Int,
            n: Int,
            spatial: Int
        ) -> (mil: String, weights: Data) {
            // Conv weight layout: [Cout=N, Cin=K, 1, 1] where W[n, k] = B[k, n]
            var wBytes = Data(capacity: n * k * 2)
            for col in 0 ..< n {
                for kk in 0 ..< k {
                    var bits = Float16(bRowMajor[kk * n + col]).bitPattern.littleEndian
                    withUnsafeBytes(of: &bits) { wBytes.append(contentsOf: $0) }
                }
            }
            let blob = ANEWeightsBlob(constants: [("w", wBytes)])
            let off = blob.headerOffset(of: "w") ?? 64
            let mil = """
                program(1.3)
                [buildInfo = dict<string, string>({{"coremltools-version", "9.0"}})]
                {
                    func main<ios18>(tensor<fp16, [1, \(k), 1, \(spatial)]> x) {
                        string pt = const()[name=string("pt"), val=string("valid")];
                        tensor<int32, [2]> st = const()[name=string("st"), val=tensor<int32, [2]>([1, 1])];
                        tensor<int32, [4]> pd = const()[name=string("pd"), val=tensor<int32, [4]>([0, 0, 0, 0])];
                        tensor<int32, [2]> dl = const()[name=string("dl"), val=tensor<int32, [2]>([1, 1])];
                        int32 gr = const()[name=string("gr"), val=int32(1)];
                        tensor<fp16, [\(n), \(k), 1, 1]> w = const()[name=string("w"), val=tensor<fp16, [\(n), \(k), 1, 1]>(BLOBFILE(path=string("\(ANEWeightsBlob.weightsPath)"), offset=uint64(\(off))))];
                        tensor<fp16, [1, \(n), 1, \(spatial)]> out = conv(dilations=dl, groups=gr, pad=pd, pad_type=pt, strides=st, weight=w, x=x)[name=string("out")];
                    } -> (out);
                }
                """
            return (mil, blob.bytes)
        }
    }
#endif
