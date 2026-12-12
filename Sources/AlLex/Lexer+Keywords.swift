extension Lexer {
    @inline(__always)
    private static func packSWAR(_ bytes: [UInt8], start: Int, length: Int) -> UInt64 {
        var packed: UInt64 = 0
        for idx in 0 ..< length {
            packed |= UInt64(bytes[start + idx]) << (UInt64(idx) * 8)
        }
        return packed
    }

    @inline(__always)
    private static func swarConst(_ ascii: StaticString) -> UInt64 {
        ascii.withUTF8Buffer { buf in
            var packed: UInt64 = 0
            for idx in 0 ..< buf.count {
                packed |= UInt64(buf[idx]) << (UInt64(idx) * 8)
            }
            return packed
        }
    }

    private static let kMod = swarConst("mod")
    private static let kUse = swarConst("use")
    private static let kPub = swarConst("pub")
    private static let kFun = swarConst("fun")
    private static let kType = swarConst("type")
    private static let kStruct = swarConst("struct")
    private static let kEnum = swarConst("enum")
    private static let kCase = swarConst("case")
    private static let kSwitch = swarConst("switch")
    private static let kDefault = swarConst("default")
    private static let kLet = swarConst("let")
    private static let kVar = swarConst("var")
    private static let kMut = swarConst("mut")
    private static let kIf = swarConst("if")
    private static let kElse = swarConst("else")
    private static let kFor = swarConst("for")
    private static let kReturn = swarConst("return")
    private static let kDefer = swarConst("defer")
    private static let kWith = swarConst("with")
    private static let kIn = swarConst("in")
    private static let kAs = swarConst("as")
    private static let kIs = swarConst("is")
    private static let kTrue = swarConst("true")
    private static let kFalse = swarConst("false")

    static func classifyKeywordSWAR(_ bytes: [UInt8], start: Int, length: Int) -> TokenKind {
        guard length >= 2 && length <= 7 else { return .ident }
        switch packSWAR(bytes, start: start, length: length) {
            case kMod: return .kwMod
            case kUse: return .kwUse
            case kPub: return .kwPub
            case kFun: return .kwFun
            case kType: return .kwType
            case kStruct: return .kwStruct
            case kEnum: return .kwEnum
            case kCase: return .kwCase
            case kSwitch: return .kwSwitch
            case kDefault: return .kwDefault
            case kLet: return .kwLet
            case kVar: return .kwVar
            case kMut: return .kwMut
            case kIf: return .kwIf
            case kElse: return .kwElse
            case kFor: return .kwFor
            case kReturn: return .kwReturn
            case kDefer: return .kwDefer
            case kWith: return .kwWith
            case kIn: return .kwIn
            case kAs: return .kwAs
            case kIs: return .kwIs
            case kTrue: return .kwTrue
            case kFalse: return .kwFalse
            default: return .ident
        }
    }
}
