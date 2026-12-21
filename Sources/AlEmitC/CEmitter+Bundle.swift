public import AlCheck
internal import AlParse

extension CEmitter {
    private static let bundleTypesHeader = """
        /* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
        #pragma once
        #include <stdbool.h>
        #include <stddef.h>
        #include <stdint.h>

        typedef struct { uint8_t *ptr; size_t count; } al_span_u8;
        typedef struct { uint32_t *ptr; size_t count; } al_span_u32;
        typedef struct { uint64_t *ptr; size_t count; } al_span_u64;
        typedef struct { size_t *ptr; size_t count; } al_span_usize;

        """

    private struct BundleItem {
        let cName: String
        let fn: FunctionDecl
        let sig: FunctionSignature
        let exported: Bool
    }

    /// Compiles a multi-file set of verified `al` modules into a freestanding C11 header + source pair
    /// suitable for linking directly into SwiftPM C targets (bootstrap seed).
    public static func emitBundle(
        _ modules: [CheckedModule],
        headerName: String = "al_bootstrap.h",
        publicSymbols: Set<String> = []
    ) -> (header: String, source: String) {
        var structNames: Set<String> = []
        var seenNames: Set<String> = []
        var items: [BundleItem] = []
        for checked in modules {
            for decl in checked.module.declarations {
                switch decl {
                    case .function(let fn) where !fn.isNative:
                        if seenNames.insert(fn.name).inserted, let sig = checked.functionTypes[fn.name] {
                            let exp = publicSymbols.isEmpty || publicSymbols.contains(fn.name)
                            items.append(BundleItem(cName: fn.name, fn: fn, sig: sig, exported: exp))
                        }
                    case .structDecl(let s):
                        structNames.insert(s.name)
                        for m in s.methods where !m.isNative {
                            let q = "\(s.name).\(m.name)"
                            let cName = "\(s.name)__\(m.name)"
                            if seenNames.insert(cName).inserted, let sig = checked.functionTypes[q] {
                                let exp = publicSymbols.isEmpty || publicSymbols.contains(cName)
                                items.append(BundleItem(cName: cName, fn: m, sig: sig, exported: exp))
                            }
                        }
                    default: break
                }
            }
        }

        var header = bundleTypesHeader
        header += "#ifdef __cplusplus\nextern \"C\" {\n#endif\n\n"
        var internalProtos = ""
        for item in items {
            let proto = cSignature(cName: item.cName, fn: item.fn, sig: item.sig)
            if item.exported {
                header += "\(proto);\n"
            } else {
                internalProtos += "AL_INTERNAL \(proto);\n"
            }
        }
        header += "\n#ifdef __cplusplus\n}\n#endif\n"

        var source = "/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */\n"
        source += "#include \"\(headerName)\"\n"
        source += "#include <stdlib.h>\n"
        source += "#if defined(__GNUC__) || defined(__clang__)\n"
        source += "#define AL_INTERNAL static inline __attribute__((unused))\n"
        source += "#else\n#define AL_INTERNAL static inline\n#endif\n\n"
        source += """
            AL_INTERNAL al_span_u8 al_heap_alloc_u8(size_t n) { return (al_span_u8){ .ptr = (uint8_t *)calloc(n ? n : 1u, 1u), .count = n }; }
            AL_INTERNAL al_span_u32 al_heap_alloc_u32(size_t n) { return (al_span_u32){ .ptr = (uint32_t *)calloc(n ? n : 1u, sizeof(uint32_t)), .count = n }; }
            AL_INTERNAL al_span_u64 al_heap_alloc_u64(size_t n) { return (al_span_u64){ .ptr = (uint64_t *)calloc(n ? n : 1u, sizeof(uint64_t)), .count = n }; }
            AL_INTERNAL al_span_usize al_heap_alloc_usize(size_t n) { return (al_span_usize){ .ptr = (size_t *)calloc(n ? n : 1u, sizeof(size_t)), .count = n }; }

            """
        if !internalProtos.isEmpty {
            source += internalProtos + "\n"
        }
        for item in items {
            let qual = item.exported ? "" : "AL_INTERNAL "
            let sigStr = cSignature(cName: item.cName, fn: item.fn, sig: item.sig)
            let isCT = item.fn.spec?.effects.contains(.constantTime) ?? false
            source += "\(qual)\(sigStr) {\n"
            source += emitBlock(
                item.fn.body,
                indent: "    ",
                isReturn: item.sig.returnType != .void,
                ctx: EmitContext(
                    isCT: isCT,
                    structNames: structNames,
                    retType: item.sig.returnType,
                    varTypes: [:],
                    fnReturnTypes: [:],
                    structLayouts: [:]
                )
            )
            source += "}\n\n"
        }
        return (header, source)
    }

    private static func cSignature(cName: String, fn: FunctionDecl, sig: FunctionSignature) -> String {
        let ret = cType(sig.returnType)
        let params = zip(fn.params, sig.params).map { "\(cType($0.1)) \($0.0.name)" }.joined(separator: ", ")
        return "\(ret) \(cName)(\(params.isEmpty ? "void" : params))"
    }

    static func emitSwitchReturn(
        subject: Expr,
        arms: [SwitchArm],
        indent: String,
        isCT: Bool,
        structNames: Set<String>
    ) -> String {
        var out = "\(indent)switch (\(emitExpr(subject, isCT: isCT, structNames: structNames))) {\n"
        for arm in arms {
            if arm.isDefault
                || arm.patterns.contains(where: {
                    if case .wildcard = $0 { return true }
                    return false
                })
            {
                out += "\(indent)    default:\n"
            } else {
                for pat in arm.patterns {
                    switch pat {
                        case .intLit(let v):
                            let lit = v > 0x7FFF_FFFF ? "\(UInt64(bitPattern: v))ULL" : "\(v)"
                            out += "\(indent)    case \(lit):\n"
                        case .bigIntLit(let v):
                            out += "\(indent)    case \(Self.cBigLiteral(v)):\n"
                        case .charLit(let c):
                            out += "\(indent)    case \(c)u:\n"
                        case .wildcard, .enumCase: break
                    }
                }
            }
            out += emitBlock(
                arm.body,
                indent: indent + "        ",
                isReturn: true,
                isCT: isCT,
                structNames: structNames
            )
        }
        out += "\(indent)}\n"
        return out
    }
}
