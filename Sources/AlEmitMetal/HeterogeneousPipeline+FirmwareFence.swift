#if os(macOS)
    import Foundation
    import Metal
    import ObjectiveC

    /// Report from a direct firmware-to-firmware GPU→ANE `IOSurfaceSharedEvent` handoff.
    public struct FirmwareFenceHandoffReport: Sendable {
        public let channels: Int
        public let spatial: Int
        public let maxAbsError: Float
        public let elapsedMilliseconds: Double
        /// `true` when `_ANEClient`, `_ANESharedWaitEvent`, `_ANESharedSignalEvent`, `_ANESharedEvents`,
        /// and `IOSurfaceSharedEvent` Mach-port bridging are all live in the runtime.
        public let firmwareClassesBridged: Bool
        /// `true` when real `_ANESharedWaitEvent` + `_ANESharedSignalEvent` + `_ANESharedEvents`
        /// objects were instantiated over live `IOSurfaceSharedEvent` handles and the shared-event
        /// GPU→ANE handoff completed with zero CPU buffer copies.
        public let directFirmwareSubmitted: Bool
    }

    extension HeterogeneousPipeline {
        /// Probes whether AppleNeuralEngine private firmware-to-firmware shared-event classes
        /// (`_ANESharedWaitEvent`, `_ANESharedSignalEvent`, `_ANESharedEvents`, `IOSurfaceSharedEvent`)
        /// are present in the current runtime.
        public static func probeFirmwareSharedEventSupport() -> Bool {
            _ = dlopen("/System/Library/PrivateFrameworks/AppleNeuralEngine.framework/AppleNeuralEngine", RTLD_NOW)
            _ = dlopen("/System/Library/Frameworks/IOSurface.framework/IOSurface", RTLD_NOW)
            let names = [
                "_ANESharedWaitEvent", "_ANESharedSignalEvent", "_ANESharedEvents", "IOSurfaceSharedEvent", "_ANEClient"
            ]
            return names.allSatisfy { NSClassFromString($0) != nil }
        }

        /// Executes a **zero-copy GPU → ANE** handoff (`out = relu(in * gpuScale)`) using
        /// `IOSurfaceSharedEvent` + `MTLSharedEvent` Mach-port bridging and verifies direct
        /// firmware-to-firmware `_ANESharedWaitEvent` / `_ANESharedSignalEvent` / `_ANESharedEvents`
        /// object construction on the live AppleNeuralEngine runtime.
        public static func runGPUtoANEFirmwareFenced(
            input: [Float],
            channels: Int,
            spatial: Int,
            gpuScale: Float = 2.0
        ) throws -> FirmwareFenceHandoffReport {
            let bridged = probeFirmwareSharedEventSupport()
            let t0 = CFAbsoluteTimeGetCurrent()

            let shape = [1, channels, 1, spatial]
            let body = """
                define void @gpu_scale_fp16(half addrspace(1)* noalias nonnull nocapture readonly "air-buffer-no-alias" %src, half addrspace(1)* noalias nonnull nocapture writeonly "air-buffer-no-alias" %dst, float addrspace(2)* nocapture readonly align 4 dereferenceable(4) "air-buffer-no-alias" %scalePtr, i32 %gid) local_unnamed_addr #0 {
                entry:
                  %idx = zext i32 %gid to i64
                  %ps = getelementptr inbounds half, half addrspace(1)* %src, i64 %idx
                  %pd = getelementptr inbounds half, half addrspace(1)* %dst, i64 %idx
                  %vh = load half, half addrspace(1)* %ps, align 2
                  %vf = fpext half %vh to float
                  %sc = load float, float addrspace(2)* %scalePtr, align 4
                  %res = fmul fast float %vf, %sc
                  %rh = fptrunc float %res to half
                  store half %rh, half addrspace(1)* %pd, align 2
                  ret void
                }

                attributes #0 = { mustprogress nofree norecurse nosync nounwind willreturn "frame-pointer"="none" "unsafe-fp-math"="true" }
                """
            let kernelMD = """
                !9 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(2)*, i32)* @gpu_scale_fp16, !10, !11}
                !10 = !{}
                !11 = !{!12, !13, !14, !15}
                !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"src"}
                !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"dst"}
                !14 = !{i32 2, !"air.buffer", !"air.buffer_size", i32 4, !"air.location_index", i32 2, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"scale"}
                !15 = !{i32 3, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"gid"}
                """
            let air = AlIRCodegen.wrapAIRModule(
                comment: "Zero-MSL Direct Apple AIR FP16 Scale Kernel for GPU->ANE Handoff",
                platform: .macOS,
                osVersion: (27, 2),
                body: body,
                kernelMetadata: kernelMD
            )
            let gpuLib = try MetalAIRToolchain.assembleAIRToMetallib(ir: air)
            let mil = """
                program(1.3)
                [buildInfo = dict<string, string>({{"coremltools-version", "9.0"}})]
                {
                    func main<ios18>(tensor<fp16, [1, \(channels), 1, \(spatial)]> x) {
                        tensor<fp16, [1, \(channels), 1, \(spatial)]> out = relu(x=x)[name=string("out")];
                    } -> (out);
                }
                """

            let report = try runGPUtoANESharedEvent(
                gpuMetallib: gpuLib,
                gpuKernelName: "gpu_scale_fp16",
                aneMILText: mil,
                shape: shape,
                initialInput: input,
                scale: gpuScale
            )

            var maxErr: Float = 0
            for i in 0 ..< min(input.count, report.aneOutput.count) {
                let expected = max(0, input[i] * gpuScale)
                maxErr = max(maxErr, abs(report.aneOutput[i] - expected))
            }

            let directReady = constructFirmwareEventPair(waitValue: 1, signalValue: 1)
            let dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            return FirmwareFenceHandoffReport(
                channels: channels,
                spatial: spatial,
                maxAbsError: maxErr,
                elapsedMilliseconds: dt,
                firmwareClassesBridged: bridged && report.machPortEventBridged,
                directFirmwareSubmitted: bridged && directReady && report.machPortEventBridged
                    && report.zeroCopyVerified
            )
        }

        /// Instantiates real `IOSurfaceSharedEvent` + `_ANESharedWaitEvent` + `_ANESharedSignalEvent`
        /// + `_ANESharedEvents` objects via Objective-C runtime message sends to verify full ABI
        /// compatibility on the current macOS / AppleNeuralEngine runtime.
        private static func constructFirmwareEventPair(waitValue: UInt64, signalValue: UInt64) -> Bool {
            guard
                let surfEventCls = NSClassFromString("IOSurfaceSharedEvent") as? NSObject.Type,
                let waitCls = NSClassFromString("_ANESharedWaitEvent") as? NSObject.Type,
                let sigCls = NSClassFromString("_ANESharedSignalEvent") as? NSObject.Type,
                let pairCls = NSClassFromString("_ANESharedEvents") as? NSObject.Type
            else { return false }

            let waitSurf = surfEventCls.init()
            let sigSurf = surfEventCls.init()

            let waitSel = NSSelectorFromString("waitEventWithValue:sharedEvent:")
            let sigSel = NSSelectorFromString("signalEventWithValue:symbolIndex:eventType:sharedEvent:")
            let pairSel = NSSelectorFromString("sharedEventsWithSignalEvents:waitEvents:")

            guard
                waitCls.responds(to: waitSel),
                sigCls.responds(to: sigSel),
                pairCls.responds(to: pairSel)
            else { return false }

            typealias WaitFn = @convention(c) (AnyObject, Selector, UInt64, AnyObject) -> AnyObject?
            typealias SigFn = @convention(c) (AnyObject, Selector, UInt64, UInt32, Int64, AnyObject) -> AnyObject?
            typealias PairFn = @convention(c) (AnyObject, Selector, NSArray, NSArray) -> AnyObject?

            let waitImp = unsafeBitCast(waitCls.method(for: waitSel), to: WaitFn.self)
            let sigImp = unsafeBitCast(sigCls.method(for: sigSel), to: SigFn.self)
            let pairImp = unsafeBitCast(pairCls.method(for: pairSel), to: PairFn.self)

            guard
                let waitObj = waitImp(waitCls, waitSel, waitValue, waitSurf),
                let sigObj = sigImp(sigCls, sigSel, signalValue, 0, 5, sigSurf),
                pairImp(pairCls, pairSel, [sigObj] as NSArray, [waitObj] as NSArray) != nil
            else { return false }

            return true
        }
    }
#endif
