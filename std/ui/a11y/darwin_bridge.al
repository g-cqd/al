/// Pure-`al` macOS `NSAccessibility` VoiceOver Bridge (`al.std.ui.a11y.darwin_bridge`).
///
/// AccessKit-class architecture with zero Swift/C++ glue:
/// - Dynamically registers `ALA11yNode : NSAccessibilityElement` via `objc_allocateClassPair` + `class_addMethod`
///   with `isAccessibilitySelectorAllowed:` capability gating, `NSAccessibilityCustomAction` support,
///   and `[view convertRect:toView:nil]` + `[window convertRectToScreen:]` screen-frame geometry.
/// - Lazy `Inactive -> Active` activation guarantees `0%` ObjC/notification overhead when VoiceOver is off.
/// - Dispatches `accessibilityPerformPress` / `setAccessibilityFocused:` / `increment` / `decrement` into a
///   lock-free `A11yActionEvent` ring buffer and wakes `NativeWindow.postWakeupEvent()`.
/// - Compiles cleanly to zero-Darwin-extern no-ops on Linux (`x86_64`/`aarch64`) and `wasm32`.
///
/// ```al
/// let br = DarwinA11yBridge(capacity: 32)
/// let ok: bool = !br.isActive && br.pollAction().kind == A11yActionKind.none
/// br.release()
/// ok
/// ```
proven mod al.std.ui.a11y.darwin_bridge

use al.std.core.protocols
use al.std.graphics.render.render
use al.std.math.geometry
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.a11y.a11y_tree
use al.std.ui.window.window

@target(darwin)
extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> u64
    fun dlsym(_ handle: u64, _ symbol: u64) -> u64
    fun objc_allocateClassPair(_ superCls: u64, _ name: Str, _ extraBytes: usize) -> u64
    fun objc_registerClassPair(_ cls: u64)
    fun class_addMethod(_ cls: u64, _ sel: u64, _ imp: u64, _ types: Str) -> bool
    fun objc_setAssociatedObject(_ obj: u64, _ key: u64, _ val: u64, _ policy: u64)
    fun objc_getAssociatedObject(_ obj: u64, _ key: u64) -> u64
}

/// Incoming assistive-technology action kind queued by VoiceOver / Voice Control / Switch Control.
pub enum A11yActionKind: u8, Equatable, Sendable {
    case none = 0, press = 1, focus = 2, increment = 3, decrement = 4, customAction = 5
}

/// Compact queued action popped by `UIAppLoop` on the main event loop turn.
pub struct A11yActionEvent: Equatable, Sendable {
    pub let kind: A11yActionKind
    pub let nodeId: u64
    pub let actionTag: u32
    pub let customIndex: u32

    pub static var empty: A11yActionEvent { A11yActionEvent(kind: .none, nodeId: 0, actionTag: 0, customIndex: 0) }
}

/// Internal runtime-bridge helpers for `ALA11yNode` class registration, AppKit constants & ring buffer.
struct DarwinA11yImpl {
    static fun keyMeta() -> u64 { ("__al_a11y_meta_key" as *u8) as u64 }

    static fun appKitConst(_ symName: Str) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let p: u64 = dlsym(0xFFFF_FFFF_FFFF_FFFE, symName as u64)
                p == 0 ? 0 : (p as *u64)[0]
            }
            default { 0 }
        }
    }

    static fun roleSymName(_ role: A11yRole) -> Str {
        switch role {
            case .button { "NSAccessibilityButtonRole" }
            case .checkbox, .switchControl { "NSAccessibilityCheckBoxRole" }
            case .radioButton, .tab { "NSAccessibilityRadioButtonRole" }
            case .tabGroup { "NSAccessibilityTabGroupRole" }
            case .list { "NSAccessibilityListRole" }
            case .row { "NSAccessibilityRowRole" }
            case .staticText, .heading { "NSAccessibilityStaticTextRole" }
            case .textField { "NSAccessibilityTextFieldRole" }
            default { DarwinA11yImpl.roleSymNameHi(role) }
        }
    }

    static fun roleSymNameHi(_ role: A11yRole) -> Str {
        switch role {
            case .slider { "NSAccessibilitySliderRole" }
            case .progressIndicator { "NSAccessibilityProgressIndicatorRole" }
            case .scrollArea { "NSAccessibilityScrollAreaRole" }
            case .toolbar { "NSAccessibilityToolbarRole" }
            case .image { "NSAccessibilityImageRole" }
            case .sheet { "NSAccessibilitySheetRole" }
            case .popover { "NSAccessibilityPopoverRole" }
            case .popUpButton { "NSAccessibilityPopUpButtonRole" }
            case .menu { "NSAccessibilityMenuRole" }
            case .menuItem { "NSAccessibilityMenuItemRole" }
            default { "NSAccessibilityGroupRole" }
        }
    }

    static fun nsStringFromTree(_ tree: A11yTree, index: u32, field: u32) -> ObjCObject spec { effects unsafe } {
        var buf = Span<u8>(stack: 256)
        let n: usize = tree.copyString(index, field: field, into: &buf)
        if n == 0 { return ObjCObject.null }
        buf[n < 255 ? n : 255] = 0
        ObjCRuntime.nsString(buf.rawPtr as Str)
    }

    static fun metaPtr(_ selfObj: u64) -> u64 spec { effects unsafe } {
        if selfObj == 0 { return 0 }
        switch Target.os {
            case .macOS { let n: ObjCObject = ObjCObject.fromRaw(objc_getAssociatedObject(selfObj, DarwinA11yImpl.keyMeta()))
                n.isNull ? 0 : n.callUInt64("unsignedLongLongValue") }
            default { 0 }
        }
    }

    static fun enqueueFromObj(_ selfObj: u64, kind: A11yActionKind) -> bool spec { effects unsafe } {
        let metaAddr: u64 = DarwinA11yImpl.metaPtr(selfObj)
        if metaAddr == 0 { return false }
        let mp: *u64 = metaAddr
        let stateBuf: u64 = mp[2]
        if stateBuf == 0 { return false }
        var st: *u64 = stateBuf
        let head: u64 = st[4]
        let tail: u64 = st[5]
        if (tail -% head) >= 32 { return false }
        let slot: u64 = 16 + ((tail & 31) * 3)
        st[slot + 0] = (kind.rawValue as u64) | ((mp[1] & 0xFFFF_FFFF) << 16)
        st[slot + 1] = mp[0]
        st[slot + 2] = 0
        st[5] = tail +% 1
        let _w: bool = NativeWindow.postWakeupEvent()
        true
    }

    static fun ensureNodeClass() -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let _ak: u64 = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", 5)
                let existing: ObjCClass = ObjCRuntime.lookupClass("ALA11yNode", image: .any)
                if existing.isValid { return existing.rawAddress }
                let sup: ObjCClass = ObjCRuntime.lookupClass("NSAccessibilityElement", image: .appKit)
                if !sup.isValid { return 0 }
                let cls: u64 = objc_allocateClassPair(sup.rawAddress, "ALA11yNode", 0)
                if cls == 0 { return 0 }
                let _m1: bool = class_addMethod(cls, ObjCRuntime.selector("accessibilityPerformPress"), alA11yPerformPress as u64, "B16@0:8")
                let _m2: bool = class_addMethod(cls, ObjCRuntime.selector("accessibilityPerformIncrement"), alA11yPerformInc as u64, "B16@0:8")
                let _m3: bool = class_addMethod(cls, ObjCRuntime.selector("accessibilityPerformDecrement"), alA11yPerformDec as u64, "B16@0:8")
                let _m4: bool = class_addMethod(cls, ObjCRuntime.selector("setAccessibilityFocused:"), alA11ySetFocused as u64, "v20@0:8B16")
                let _m5: bool = class_addMethod(cls, ObjCRuntime.selector("isAccessibilitySelectorAllowed:"), alA11ySelectorAllowed as u64, "B24@0:8:16")
                let _m6: bool = class_addMethod(cls, ObjCRuntime.selector("alPerformCustomAction:"), alA11yCustomAction as u64, "B24@0:8@16")
                objc_registerClassPair(cls)
                cls
            }
            default { 0 }
        }
    }

    static fun invokeRectConvert(
        target: ObjCObject, selector: Str, inRect: Span<f64>, hasExtra: bool, outRect: inout Span<f64>
    ) -> bool spec { effects unsafe } {
        let invCls: ObjCClass = ObjCRuntime.lookupClass("NSInvocation", image: .foundation)
        let sel: u64 = ObjCRuntime.selector(selector)
        if !invCls.isValid || sel == 0 { return false }
        let sig: ObjCObject = target.send1UInt("methodSignatureForSelector:", sel)
        let inv: ObjCObject = sig.isValid ? invCls.send1Object("invocationWithMethodSignature:", sig) : ObjCObject.null
        if inv.isNull { return false }
        inv.callVoidObject("setTarget:", target)
        inv.callVoidUInt("setSelector:", sel)
        inv.callVoid2UInt("setArgument:atIndex:", inRect.rawPtr as u64, 2)
        if hasExtra {
            var ex = Span<u64>(stack: 1)
            ex[0] = 0
            inv.callVoid2UInt("setArgument:atIndex:", ex.rawPtr as u64, 3)
        }
        inv.callVoid("invoke")
        inv.callVoidUInt("getReturnValue:", outRect.rawPtr as u64)
        true
    }

    static fun convertFrameToScreen(nsView: ObjCObject, bounds: Rect, outRect: inout Span<f64>) spec { effects unsafe } {
        outRect[0] = bounds.x as f64
        outRect[1] = bounds.y as f64
        outRect[2] = bounds.width as f64
        outRect[3] = bounds.height as f64
        if Target.os != .macOS || nsView.isNull { return }
        let win: ObjCObject = nsView.send0("window")
        if win.isNull { return }
        var vb = Span<f64>(stack: 4)
        nsView.callRect("bounds", scratch: vb.rawPtr as u64)
        var localR = Span<f64>(stack: 4)
        localR[0] = bounds.x as f64
        localR[1] = nsView.callBool("isFlipped") ? (bounds.y as f64) : (vb[3] - (bounds.y as f64) - (bounds.height as f64))
        localR[2] = bounds.width as f64
        localR[3] = bounds.height as f64
        var winRect = Span<f64>(stack: 4)
        var scrRect = Span<f64>(stack: 4)
        if DarwinA11yImpl.invokeRectConvert(nsView, selector: "convertRect:toView:", inRect: localR, hasExtra: true, &winRect)
            && DarwinA11yImpl.invokeRectConvert(win, selector: "convertRectToScreen:", inRect: winRect, hasExtra: false, &scrRect) {
            for i in 0..4 { outRect[i] = scrRect[i] }
        }
    }
}

/// Pure-`al` macOS `NSAccessibility` bridge (`lazy` activation, `0` leaks, `0` Darwin externs on Linux/WASM).
pub linear struct DarwinA11yBridge: Releasable {
    let stateBuf: u64
    let nodeIds: u64
    let objcNodes: u64
    let nodeMeta: u64
    pub let capacity: u32

    invariant { self.capacity >= 16 && self.capacity <= 2048 }

    /// Allocates a dormant `DarwinA11yBridge` (`0%` VoiceOver overhead until activated).
    pub init(capacity: u32 = 256) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 2048 ? 2048 : capacity)
        let st: u64 = unsafe { allocateZeroed(112, stride: 8) }
        if st != 0 { unsafe { var sp: *u64 = st
            sp[2] = cap as u64 } }
        Self(
            stateBuf: st, nodeIds: unsafe { allocateZeroed(cap as u64, stride: 8) },
            objcNodes: unsafe { allocateZeroed(cap as u64, stride: 8) },
            nodeMeta: unsafe { allocateZeroed((cap as u64) * 3, stride: 8) }, capacity: cap
        )
    }

    pub var isActive: bool { self.stateBuf != 0 && unsafe { (self.stateBuf as *u64)[0] != 0 } }
    pub var liveElementCount: u32 { self.stateBuf == 0 ? 0 : (unsafe { (self.stateBuf as *u64)[3] } as u32) }
    pub fun attachToView(_ nsViewRaw: u64) spec { effects unsafe } { if self.stateBuf != 0 { var sp: *u64 = self.stateBuf
        sp[1] = nsViewRaw } }
    pub fun activate() { if self.stateBuf != 0 { unsafe { var sp: *u64 = self.stateBuf
        sp[0] = 1 } } }

    private fun findSlot(_ nodeId: u64) -> u32 spec { effects unsafe } {
        let n = (self.stateBuf as *u64)[3] as u32
        let ids: *u64 = self.nodeIds
        for i in 0..(n as usize) { if ids[i as u64] == nodeId { return i as u32 } }
        0xFFFF_FFFF
    }

    private fun getOrCreateElement(node: A11yNode) -> ObjCObject spec { effects unsafe } {
        if Target.os != .macOS || self.stateBuf == 0 { return ObjCObject.null }
        let existing: u32 = self.findSlot(node.nodeId)
        var objs: *u64 = self.objcNodes
        if existing != 0xFFFF_FFFF { return ObjCObject.fromRaw(objs[existing as u64]) }
        var st: *u64 = self.stateBuf
        let count = st[3] as u32
        if count >= self.capacity { return ObjCObject.null }
        let cls: u64 = DarwinA11yImpl.ensureNodeClass()
        if cls == 0 { return ObjCObject.null }
        let el: ObjCObject = ObjCClass.fromRaw(cls).allocInit()
        if el.isNull { return ObjCObject.null }
        var ids: *u64 = self.nodeIds
        var meta: *u64 = self.nodeMeta
        let mBase: u64 = (count as u64) * 3
        ids[count as u64] = node.nodeId
        objs[count as u64] = el.rawAddress
        meta[mBase + 0] = node.nodeId
        meta[mBase + 1] = node.packedMeta
        meta[mBase + 2] = self.stateBuf
        let numCls: ObjCClass = ObjCRuntime.lookupClass("NSNumber", image: .foundation)
        let metaNum: ObjCObject = numCls.isValid ? numCls.send1UInt("numberWithUnsignedLongLong:", self.nodeMeta + mBase * 8) : ObjCObject.null
        if metaNum.isValid { switch Target.os { case .macOS { objc_setAssociatedObject(el.rawAddress, DarwinA11yImpl.keyMeta(), metaNum.rawAddress, 1) } default {} } }
        st[3] = (count + 1) as u64
        el
    }

    private static fun setElementBoolValue(_ el: ObjCObject, node: A11yNode) spec { effects unsafe } {
        let isBoolRole: bool = node.role == .checkbox || node.role == .switchControl || node.role == .tab || node.role == .radioButton
        if !isBoolRole { return }
        let numCls: ObjCClass = ObjCRuntime.lookupClass("NSNumber", image: .foundation)
        let bVal: u64 = node.state.contains(A11yState.checked) || node.state.contains(A11yState.selected) ? 1 : 0
        if numCls.isValid { el.callVoidObject("setAccessibilityValue:", numCls.send1UInt("numberWithUnsignedLongLong:", bVal)) }
    }

    private static fun setElementTextAndValue(_ el: ObjCObject, _ tree: A11yTree, node: A11yNode) spec { effects unsafe } {
        let lbl: ObjCObject = DarwinA11yImpl.nsStringFromTree(tree, index: node.index, field: 0)
        if node.role == .staticText || node.role == .heading {
            if lbl.isValid { el.callVoidObject("setAccessibilityValue:", lbl) }
            return
        }
        if node.role == .window { return }
        if lbl.isValid {
            el.callVoidObject("setAccessibilityLabel:", lbl)
            el.callVoidObject("setAccessibilityTitle:", lbl)
        }
        let valStr: ObjCObject = DarwinA11yImpl.nsStringFromTree(tree, index: node.index, field: 1)
        if valStr.isValid {
            el.callVoidObject("setAccessibilityValue:", valStr)
        } else {
            DarwinA11yBridge.setElementBoolValue(el, node: node)
        }
    }

    private fun updateElementProperties(_ el: ObjCObject, _ tree: A11yTree, node: A11yNode, nsView: ObjCObject) spec { effects unsafe } {
        let rolePtr: u64 = DarwinA11yImpl.appKitConst(DarwinA11yImpl.roleSymName(node.role))
        if rolePtr != 0 { el.callVoidObject("setAccessibilityRole:", ObjCObject.fromRaw(rolePtr)) }
        el.callVoidUInt("setAccessibilityElement:", (node.role != .window && node.isAccessible) ? 1 : 0)
        el.callVoidUInt("setAccessibilityEnabled:", node.isDisabled ? 0 : 1)
        el.callVoidUInt("setAccessibilityFocused:", node.state.contains(A11yState.focused) ? 1 : 0)
        el.callVoidUInt("setAccessibilitySelected:", node.state.contains(A11yState.selected) ? 1 : 0)
        DarwinA11yBridge.setElementTextAndValue(el, tree, node: node)
        let hint: ObjCObject = DarwinA11yImpl.nsStringFromTree(tree, index: node.index, field: 2)
        if hint.isValid { el.callVoidObject("setAccessibilityHelp:", hint) }
        var scr = Span<f64>(stack: 4)
        DarwinA11yImpl.convertFrameToScreen(nsView: nsView, bounds: node.bounds, outRect: &scr)
        el.callVoidRect("setAccessibilityFrame:", scr[0], scr[1], scr[2], scr[3])
    }

    private static fun postNotifMacOS(_ elRaw: u64, _ nConst: u64) spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let fnPtr: u64 = dlsym(0xFFFF_FFFF_FFFF_FFFE, "NSAccessibilityPostNotification" as u64)
                if fnPtr != 0 { let _r: u64 = UnsafeRawBuffer.call2(fnPtr as Str, elRaw, nConst) }
            }
            default {}
        }
    }
    private fun releaseOneWrapper(_ raw: u64) spec { effects unsafe } {
        if raw == 0 || Target.os != .macOS { return }
        switch Target.os {
            case .macOS { objc_setAssociatedObject(raw, DarwinA11yImpl.keyMeta(), 0, 1)
                ObjCObject.fromRaw(raw).releaseObject() }
            default {}
        }
    }

    private fun postDiffs(_ tree: A11yTree) -> u32 spec { effects unsafe } {
        let dc: u32 = tree.diffCount
        var posted: u32 = 0
        var deferredFocusBoolId: u64 = 0
        for i in 0..(dc as usize) {
            let ev: A11yDiffEvent = tree.diffAt(i as u32)
            if ev.kind == .valueChanged && ev.isFocusedBool {
                deferredFocusBoolId = ev.nodeId
                continue
            }
            let slot: u32 = self.findSlot(ev.nodeId)
            if slot == 0xFFFF_FFFF { continue }
            let notifSym: Str = switch ev.kind {
                case .focusChanged { "NSAccessibilityFocusedUIElementChangedNotification" }
                case .valueChanged { "NSAccessibilityValueChangedNotification" }
                case .labelChanged { "NSAccessibilityTitleChangedNotification" }
                case .selectionChanged { "NSAccessibilitySelectedRowsChangedNotification" }
                case .nodeRemoved { "NSAccessibilityUIElementDestroyedNotification" }
                default { "" }
            }
            let nConst: u64 = (notifSym as *u8)[0] != 0 ? DarwinA11yImpl.appKitConst(notifSym) : 0
            if nConst != 0 {
                DarwinA11yBridge.postNotifMacOS((self.objcNodes as *u64)[slot as u64], nConst)
                posted += 1
            }
        }
        if deferredFocusBoolId != 0 {
            let slot: u32 = self.findSlot(deferredFocusBoolId)
            let nConst: u64 = DarwinA11yImpl.appKitConst("NSAccessibilityValueChangedNotification")
            if slot != 0xFFFF_FFFF && nConst != 0 {
                DarwinA11yBridge.postNotifMacOS((self.objcNodes as *u64)[slot as u64], nConst)
                posted += 1
            }
        }
        posted
    }

    private fun syncOneNode(_ tree: A11yTree, node: A11yNode, nsView: ObjCObject, children: ObjCObject) spec { effects unsafe } {
        if !node.isAccessible { return }
        let el: ObjCObject = self.getOrCreateElement(node: node)
        if el.isNull { return }
        let slot: u32 = self.findSlot(node.nodeId)
        if slot != 0xFFFF_FFFF {
            var mp: *u64 = self.nodeMeta
            mp[(slot as u64) * 3 + 1] = node.packedMeta
        }
        self.updateElementProperties(el, tree, node: node, nsView: nsView)
        if nsView.isValid { el.callVoidObject("setAccessibilityParent:", nsView) }
        if children.isValid && node.role != .window { children.callVoidObject("addObject:", el) }
    }

    /// Synchronizes live `ALA11yNode` wrappers and posts deferred `NSAccessibility` diff notifications (no-op if inactive).
    pub fun syncAndPostNotifications(_ tree: A11yTree) -> u32 {
        if !self.isActive || Target.os != .macOS || self.stateBuf == 0 { return 0 }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let nsView: ObjCObject = unsafe { ObjCObject.fromRaw((self.stateBuf as *u64)[1]) }
        let arrCls: ObjCClass = ObjCRuntime.lookupClass("NSMutableArray", image: .any)
        let children: ObjCObject = arrCls.isValid ? unsafe { arrCls.allocInit() } : ObjCObject.null
        for i in 0..(tree.nodeCount as usize) {
            unsafe { self.syncOneNode(tree, node: tree.nodeAt(i as u32), nsView: nsView, children: children) }
        }
        if nsView.isValid && children.isValid { unsafe { nsView.callVoidObject("setAccessibilityChildren:", children) } }
        if children.isValid { unsafe { children.releaseObject() } }
        unsafe { self.postDiffs(tree) }
    }

    /// Attaches a named `NSAccessibilityCustomAction` to cached element `nodeId` (VoiceOver Actions Rotor).
    pub fun addCustomAction(nodeId: u64, name: Str) -> bool {
        if !self.isActive || Target.os != .macOS || self.stateBuf == 0 { return false }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let slot: u32 = unsafe { self.findSlot(nodeId) }
        if slot == 0xFFFF_FFFF { return false }
        let el: ObjCObject = unsafe { ObjCObject.fromRaw((self.objcNodes as *u64)[slot as u64]) }
        let actCls: ObjCClass = ObjCRuntime.lookupClass("NSAccessibilityCustomAction", image: .appKit)
        if !actCls.isValid { return false }
        let allocAct: ObjCObject = unsafe { actCls.send0("alloc") }
        let sel: u64 = unsafe { ObjCRuntime.selector("alPerformCustomAction:") }
        let nsName: ObjCObject = unsafe { ObjCRuntime.nsString(name) }
        if allocAct.isNull || sel == 0 || nsName.isNull { return false }
        let act: ObjCObject = unsafe { allocAct.send3UInt("initWithName:target:selector:", nsName.rawAddress, el.rawAddress, sel) }
        if act.isNull { return false }
        let arrCls: ObjCClass = ObjCRuntime.lookupClass("NSArray", image: .any)
        let arr: ObjCObject = arrCls.isValid ? unsafe { arrCls.send1Object("arrayWithObject:", act) } : ObjCObject.null
        if arr.isValid { unsafe { el.callVoidObject("setAccessibilityCustomActions:", arr) } }
        unsafe { act.releaseObject() }
        arr.isValid
    }

    /// Returns the raw cached `ALA11yNode` ObjC address for `nodeId` (`0` if absent, `effects unsafe`).
    pub fun elementAddress(nodeId: u64) -> u64 spec { effects unsafe } {
        if self.stateBuf == 0 { return 0 }
        let slot: u32 = self.findSlot(nodeId)
        slot == 0xFFFF_FFFF ? 0 : (self.objcNodes as *u64)[slot as u64]
    }

    private static fun decodeActionKind(_ raw: u8) -> A11yActionKind {
        switch raw {
            case 1 { A11yActionKind.press }
            case 2 { A11yActionKind.focus }
            case 3 { A11yActionKind.increment }
            case 4 { A11yActionKind.decrement }
            case 5 { A11yActionKind.customAction }
            default { A11yActionKind.none }
        }
    }
    pub fun pollAction() -> A11yActionEvent {
        if self.stateBuf == 0 { return A11yActionEvent.empty }
        unsafe {
            var st: *u64 = self.stateBuf
            let head: u64 = st[4]
            if head == st[5] { return A11yActionEvent.empty }
            let slot: u64 = 16 + ((head & 31) * 3)
            let w0: u64 = st[slot + 0]
            let nid: u64 = st[slot + 1]
            st[4] = head +% 1
            A11yActionEvent(kind: DarwinA11yBridge.decodeActionKind((w0 & 0xFF) as u8), nodeId: nid, actionTag: ((w0 >> 16) & 0xFFFF_FFFF) as u32, customIndex: ((w0 >> 48) & 0xFFFF) as u32)
        }
    }

    /// Releases all retained `ALA11yNode` wrappers and backing storage cleanly (`0` leaks).
    pub consuming fun release() {
        if Target.os == .macOS && self.stateBuf != 0 {
            let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
            let n = unsafe { (self.stateBuf as *u64)[3] } as u32
            let objs: *u64 = self.objcNodes
            for i in 0..(n as usize) { unsafe { self.releaseOneWrapper(objs[i as u64]) } }
        }
        let ptrs: Span<u64> = [self.stateBuf, self.nodeIds, self.objcNodes, self.nodeMeta]
        for i in 0..ptrs.count { if ptrs[i] != 0 { unsafe { UnsafeRawBuffer.free(ptrs[i]) } } }
    }
}

@export("C")
pub fun alA11yPerformPress(_ selfObj: u64, _ sel: u64) -> bool { let _u: u64 = sel
    unsafe { DarwinA11yImpl.enqueueFromObj(selfObj, kind: .press) } }
@export("C")
pub fun alA11yPerformInc(_ selfObj: u64, _ sel: u64) -> bool { let _u: u64 = sel
    unsafe { DarwinA11yImpl.enqueueFromObj(selfObj, kind: .increment) } }
@export("C")
pub fun alA11yPerformDec(_ selfObj: u64, _ sel: u64) -> bool { let _u: u64 = sel
    unsafe { DarwinA11yImpl.enqueueFromObj(selfObj, kind: .decrement) } }
@export("C")
pub fun alA11ySetFocused(_ selfObj: u64, _ sel: u64, _ focused: bool) { let _u: u64 = sel
    if focused { let _ok: bool = unsafe { DarwinA11yImpl.enqueueFromObj(selfObj, kind: .focus) } } }
@export("C")
pub fun alA11yCustomAction(_ selfObj: u64, _ sel: u64, _ actionObj: u64) -> bool { let _u: u64 = sel ^ actionObj
    unsafe { DarwinA11yImpl.enqueueFromObj(selfObj, kind: .customAction) } }

@export("C")
pub fun alA11ySelectorAllowed(_ selfObj: u64, _ cmdSel: u64, _ querySel: u64) -> bool {
    let _u: u64 = cmdSel
    let metaAddr: u64 = unsafe { DarwinA11yImpl.metaPtr(selfObj) }
    if metaAddr == 0 { return Target.os == .macOS && selfObj != 0 }
    let packed: u64 = unsafe { (metaAddr as *u64)[1] }
    let role: A11yRole = A11yRole.fromRaw(((packed >> 32) & 0xFF) as u8)
    let state = A11yState(rawValue: ((packed >> 40) & 0xFFFF_FFFF) as u32)
    if querySel == unsafe { ObjCRuntime.selector("accessibilityPerformPress") } { return !state.contains(A11yState.disabled) && role.isInteractive }
    if querySel == unsafe { ObjCRuntime.selector("accessibilityPerformIncrement") } || querySel == unsafe { ObjCRuntime.selector("accessibilityPerformDecrement") } {
        return !state.contains(A11yState.disabled) && role == .slider
    }
    true
}

suite "DarwinA11yBridge lazy activation & action queue" {
    test "remains inactive until activated and cleanly queues/releases" {
        let br = DarwinA11yBridge(capacity: 32)
        expect(!br.isActive && br.liveElementCount == 0 && br.pollAction().kind == A11yActionKind.none)
        br.activate()
        expect(br.isActive)
        br.release()
    }
}
