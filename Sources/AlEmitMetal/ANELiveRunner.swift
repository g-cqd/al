public import Foundation

#if os(macOS)
    internal import Darwin
    internal import IOSurface
    internal import ObjectiveC
    internal import Synchronization

    /// Live physical Apple Neural Engine executor on macOS (M1–M6) invoking `AppleNeuralEngine.framework`'s
    /// `_ANEInMemoryModel` with 64-byte-strided `IOSurface` buffers.
    public enum ANELiveRunner {
        private static let lifecycleLock = NSLock()
        private static let qos: UInt32 = 21

        /// Evaluates a compiled MIL `program(1.3)` + optional `weights/weight.bin` LIVE on the host ANE.
        /// `inputs` must follow strict UTF-8 ASCII MIL parameter order, each containing `C * S` floats
        /// for `shape = [1, C, 1, S]`. Returns the first output tensor as `C * S` floats.
        public static func evaluateFP16(
            milText: String,
            weights: Data = Data(),
            shape: [Int],
            inputs: [[Float]]
        ) throws(MetalEmitError) -> [Float] {
            guard shape.count == 4, shape[0] == 1, shape[2] == 1, shape[1] > 0, shape[3] > 0 else {
                throw MetalEmitError("ANELiveRunner requires 4D NCHW shape [1, C, 1, S]")
            }
            let channels = shape[1]
            let spatial = shape[3]
            let logicalElems = channels * spatial
            let paddedSpatial = ((spatial + 31) / 32) * 32
            let surfaceBytes = channels * paddedSpatial * 2
            for (idx, arr) in inputs.enumerated() where arr.count != logicalElems {
                throw MetalEmitError("input[\(idx)] count \(arr.count) != expected \(logicalElems)")
            }

            let fw = "/System/Library/PrivateFrameworks/AppleNeuralEngine.framework/AppleNeuralEngine"
            guard dlopen(fw, RTLD_NOW) != nil else {
                throw MetalEmitError("AppleNeuralEngine.framework unavailable")
            }
            guard
                let descClass = objc_getClass("_ANEInMemoryModelDescriptor"),
                let modelClass = objc_getClass("_ANEInMemoryModel"),
                let reqClass = objc_getClass("_ANERequest"),
                let surfObjClass = objc_getClass("_ANEIOSurfaceObject")
            else {
                throw MetalEmitError("required _ANE* runtime classes unavailable")
            }

            let model = try compileAndLoad(
                milText: milText,
                weights: weights,
                descClass: descClass,
                modelClass: modelClass
            )
            defer { unloadModel(model) }

            var inSurfaces: [IOSurfaceRef] = []
            for values in inputs {
                let surf = try makeSurface(bytes: surfaceBytes)
                writeFP16Strided(values, channels: channels, spatial: spatial, paddedSpatial: paddedSpatial, to: surf)
                inSurfaces.append(surf)
            }
            let outSurface = try makeSurface(bytes: surfaceBytes)

            let request = try buildRequest(
                reqClass: reqClass,
                inputs: inSurfaces.map { wrapSurface($0, surfObjClass: surfObjClass) },
                inputIndices: (0 ..< inSurfaces.count).map { NSNumber(value: $0) },
                outputs: [wrapSurface(outSurface, surfObjClass: surfObjClass)],
                outputIndices: [NSNumber(value: 0)]
            )
            try evaluateModel(model, request: request)
            return readFP16Strided(from: outSurface, channels: channels, spatial: spatial, paddedSpatial: paddedSpatial)
        }

        private static var msgSendPtr: UnsafeMutableRawPointer {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend")!
        }

        private static func rawPtr(_ obj: AnyObject) -> UnsafeMutableRawPointer {
            Unmanaged.passUnretained(obj).toOpaque()
        }

        private static func compileAndLoad(
            milText: String,
            weights: Data,
            descClass: Any,
            modelClass: Any
        ) throws(MetalEmitError) -> AnyObject {
            lifecycleLock.lock()
            defer { lifecycleLock.unlock() }
            let result = autoreleasepool {
                compileAndLoadLocked(
                    milText: milText,
                    weights: weights,
                    descClass: descClass,
                    modelClass: modelClass
                )
            }
            return try result.get()
        }

        private static func compileAndLoadLocked(
            milText: String,
            weights: Data,
            descClass: Any,
            modelClass: Any
        ) -> Result<AnyObject, MetalEmitError> {
            let milData = Data(milText.utf8) as NSData
            let weightEntry: NSDictionary = ["offset": NSNumber(value: 0), "data": weights as NSData]
            let weightDict: NSDictionary = ["@model_path/weights/weight.bin": weightEntry]

            typealias DescFn =
                @convention(c) (
                    UnsafeRawPointer, Selector, UnsafeRawPointer, UnsafeRawPointer, UnsafeRawPointer?
                ) -> Unmanaged<AnyObject>?
            typealias ModelFn =
                @convention(c) (
                    UnsafeRawPointer, Selector, UnsafeRawPointer
                ) -> Unmanaged<AnyObject>?
            typealias HexFn = @convention(c) (UnsafeRawPointer, Selector) -> Unmanaged<AnyObject>?
            let descFn = unsafeBitCast(msgSendPtr, to: DescFn.self)
            let modelFn = unsafeBitCast(msgSendPtr, to: ModelFn.self)
            let hexFn = unsafeBitCast(msgSendPtr, to: HexFn.self)

            let descClsPtr = unsafeBitCast(descClass as AnyObject, to: UnsafeRawPointer.self)
            let modelClsPtr = unsafeBitCast(modelClass as AnyObject, to: UnsafeRawPointer.self)
            guard
                let desc = descFn(
                    descClsPtr,
                    NSSelectorFromString("modelWithMILText:weights:optionsPlist:"),
                    rawPtr(milData),
                    rawPtr(weightDict),
                    nil
                )?
                .takeUnretainedValue(),
                let model = modelFn(
                    modelClsPtr,
                    NSSelectorFromString("inMemoryModelWithDescriptor:"),
                    rawPtr(desc)
                )?
                .takeUnretainedValue(),
                let ident = hexFn(rawPtr(model), NSSelectorFromString("hexStringIdentifier"))?
                    .takeUnretainedValue() as? String
            else {
                return .failure(MetalEmitError("_ANEInMemoryModel creation failed"))
            }
            return stageAndLoadBundle(model: model, ident: ident, milText: milText, weights: weights)
        }

        private static func stageAndLoadBundle(
            model: AnyObject,
            ident: String,
            milText: String,
            weights: Data
        ) -> Result<AnyObject, MetalEmitError> {
            let fm = FileManager.default
            let bundleDir = fm.temporaryDirectory.appendingPathComponent(ident)
            let weightsDir = bundleDir.appendingPathComponent("weights")
            defer { try? fm.removeItem(at: bundleDir) }
            do {
                try? fm.removeItem(at: bundleDir)
                try fm.createDirectory(at: weightsDir, withIntermediateDirectories: true)
                try Data(milText.utf8).write(to: bundleDir.appendingPathComponent("model.mil"))
                try weights.write(to: weightsDir.appendingPathComponent("weight.bin"))
            } catch {
                return .failure(MetalEmitError("failed to stage ANE bundle: \(error)"))
            }

            typealias CLFn =
                @convention(c) (
                    UnsafeRawPointer, Selector, UInt32, UnsafeRawPointer, UnsafeMutablePointer<UnsafeRawPointer?>?
                ) -> Bool
            let clFn = unsafeBitCast(msgSendPtr, to: CLFn.self)
            let emptyOpts: NSDictionary = [:]
            var errPtr: UnsafeRawPointer?
            let compileSel = NSSelectorFromString("compileWithQoS:options:error:")
            if !clFn(rawPtr(model), compileSel, qos, rawPtr(emptyOpts), &errPtr) {
                return .failure(MetalEmitError("ANE compileWithQoS failed: \(describeNSError(errPtr))"))
            }
            errPtr = nil
            let loadSel = NSSelectorFromString("loadWithQoS:options:error:")
            if !clFn(rawPtr(model), loadSel, qos, rawPtr(emptyOpts), &errPtr) {
                return .failure(MetalEmitError("ANE loadWithQoS failed: \(describeNSError(errPtr))"))
            }
            return .success(model)
        }

        private static func buildRequest(
            reqClass: Any,
            inputs: [AnyObject],
            inputIndices: [NSNumber],
            outputs: [AnyObject],
            outputIndices: [NSNumber]
        ) throws(MetalEmitError) -> AnyObject {
            typealias ReqFn =
                @convention(c) (
                    UnsafeRawPointer, Selector, UnsafeRawPointer, UnsafeRawPointer,
                    UnsafeRawPointer, UnsafeRawPointer, UnsafeRawPointer?, UnsafeRawPointer?, UnsafeRawPointer
                ) -> Unmanaged<AnyObject>?
            let fn = unsafeBitCast(msgSendPtr, to: ReqFn.self)
            let clsPtr = unsafeBitCast(reqClass as AnyObject, to: UnsafeRawPointer.self)
            let sel = NSSelectorFromString(
                "requestWithInputs:inputIndices:outputs:outputIndices:weightsBuffer:perfStats:procedureIndex:"
            )
            let inArr = inputs as NSArray
            let inIdx = inputIndices as NSArray
            let outArr = outputs as NSArray
            let outIdx = outputIndices as NSArray
            let procIdx = NSNumber(value: 0)
            guard
                let req = fn(
                    clsPtr,
                    sel,
                    rawPtr(inArr),
                    rawPtr(inIdx),
                    rawPtr(outArr),
                    rawPtr(outIdx),
                    nil,
                    nil,
                    rawPtr(procIdx)
                )?
                .takeUnretainedValue()
            else {
                throw MetalEmitError("_ANERequest creation failed")
            }
            return req
        }

        private static func evaluateModel(_ model: AnyObject, request: AnyObject) throws(MetalEmitError) {
            typealias EvalFn =
                @convention(c) (
                    UnsafeRawPointer, Selector, UInt32, UnsafeRawPointer, UnsafeRawPointer,
                    UnsafeMutablePointer<UnsafeRawPointer?>?
                ) -> Bool
            let fn = unsafeBitCast(msgSendPtr, to: EvalFn.self)
            let emptyOpts: NSDictionary = [:]
            var errPtr: UnsafeRawPointer?
            let sel = NSSelectorFromString("evaluateWithQoS:options:request:error:")
            guard fn(rawPtr(model), sel, qos, rawPtr(emptyOpts), rawPtr(request), &errPtr) else {
                throw MetalEmitError("ANE evaluateWithQoS failed: \(describeNSError(errPtr))")
            }
        }

        private static func unloadModel(_ model: AnyObject) {
            typealias UnloadFn =
                @convention(c) (
                    UnsafeRawPointer, Selector, UInt32, UnsafeMutablePointer<UnsafeRawPointer?>?
                ) -> Bool
            let fn = unsafeBitCast(msgSendPtr, to: UnloadFn.self)
            var errPtr: UnsafeRawPointer?
            _ = fn(rawPtr(model), NSSelectorFromString("unloadWithQoS:error:"), qos, &errPtr)
        }

        private static func wrapSurface(_ surface: IOSurfaceRef, surfObjClass: Any) -> AnyObject {
            typealias WrapFn = @convention(c) (UnsafeRawPointer, Selector, IOSurfaceRef) -> Unmanaged<AnyObject>
            let fn = unsafeBitCast(msgSendPtr, to: WrapFn.self)
            let clsPtr = unsafeBitCast(surfObjClass as AnyObject, to: UnsafeRawPointer.self)
            return fn(clsPtr, NSSelectorFromString("objectWithIOSurface:"), surface).takeUnretainedValue()
        }

        private static func describeNSError(_ ptr: UnsafeRawPointer?) -> String {
            guard let ptr else { return "unknown" }
            let obj = Unmanaged<AnyObject>.fromOpaque(ptr).takeUnretainedValue()
            return (obj as? NSError)?.localizedDescription ?? "\(obj)"
        }

        private static func makeSurface(bytes: Int) throws(MetalEmitError) -> IOSurfaceRef {
            let alloc = max(bytes, 64)
            let props: [IOSurfacePropertyKey: Any] = [
                .width: alloc, .height: 1, .bytesPerElement: 1,
                .bytesPerRow: alloc, .allocSize: alloc, .pixelFormat: 0
            ]
            guard let surf = IOSurfaceCreate(props as CFDictionary) else {
                throw MetalEmitError("IOSurfaceCreate(\(alloc)B) failed")
            }
            if IOSurfaceLock(surf, [], nil) == kIOReturnSuccess {
                memset(IOSurfaceGetBaseAddress(surf), 0, alloc)
                IOSurfaceUnlock(surf, [], nil)
            }
            return surf
        }

        private static func writeFP16Strided(
            _ values: [Float],
            channels: Int,
            spatial: Int,
            paddedSpatial: Int,
            to surface: IOSurfaceRef
        ) {
            guard IOSurfaceLock(surface, [], nil) == kIOReturnSuccess else { return }
            defer { IOSurfaceUnlock(surface, [], nil) }
            let dst = IOSurfaceGetBaseAddress(surface).assumingMemoryBound(to: UInt16.self)
            for c in 0 ..< channels {
                for s in 0 ..< spatial { dst[c * paddedSpatial + s] = Float16(values[c * spatial + s]).bitPattern }
            }
        }

        private static func readFP16Strided(
            from surface: IOSurfaceRef,
            channels: Int,
            spatial: Int,
            paddedSpatial: Int
        ) -> [Float] {
            guard IOSurfaceLock(surface, .readOnly, nil) == kIOReturnSuccess else { return [] }
            defer { IOSurfaceUnlock(surface, .readOnly, nil) }
            let src = IOSurfaceGetBaseAddress(surface).assumingMemoryBound(to: UInt16.self)
            var out = [Float](repeating: 0, count: channels * spatial)
            for c in 0 ..< channels {
                for s in 0 ..< spatial { out[c * spatial + s] = Float(Float16(bitPattern: src[c * paddedSpatial + s])) }
            }
            return out
        }
    }
#endif
