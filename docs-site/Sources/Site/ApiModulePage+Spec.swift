internal import Esperluette
internal import Foundation

struct SymbolSpecTag: Sendable {
    enum Tone: Sendable {
        case proof
        case guarantee
        case warn
        case neutral
    }

    let label: String
    let tone: Tone
}

enum SymbolSpecParser {
    static func parse(specSummary: String?, proofStatus: String?) -> [SymbolSpecTag] {
        var tags: [SymbolSpecTag] = []
        if let proof = proofStatus, !proof.isEmpty {
            if proof.contains("IC3") {
                tags.append(SymbolSpecTag(label: "IC3 Proven", tone: .proof))
            } else if proof.contains("PROVEN") || proof.contains("VERIFIED") {
                tags.append(SymbolSpecTag(label: "FormalSAT Proven", tone: .proof))
            }
        }
        guard let spec = specSummary, !spec.isEmpty else { return tags }

        for rawPart in spec.split(separator: "·") {
            let part = rawPart.trimmingCharacters(in: .whitespaces)
            if part.hasPrefix("effects ") {
                let rawEffects = part.dropFirst("effects ".count)
                for eff in rawEffects.split(separator: ",") {
                    let token = eff.trimmingCharacters(in: .whitespaces)
                    if let tag = tagForEffect(token) {
                        tags.append(tag)
                    }
                }
            } else if !part.isEmpty {
                tags.append(SymbolSpecTag(label: part, tone: .neutral))
            }
        }
        return tags
    }

    private static func tagForEffect(_ token: String) -> SymbolSpecTag? {
        switch token {
            case "none":
                return SymbolSpecTag(label: "Pure", tone: .guarantee)
            case "no_alloc":
                return SymbolSpecTag(label: "No Alloc", tone: .guarantee)
            case "no_recursion":
                return SymbolSpecTag(label: "No Recursion", tone: .guarantee)
            case "constant_time":
                return SymbolSpecTag(label: "Constant-Time", tone: .proof)
            case "unsafe":
                return SymbolSpecTag(label: "Unsafe", tone: .warn)
            case "":
                return nil
            default:
                if token.hasPrefix("io<"), token.hasSuffix(">") {
                    let inner = token.dropFirst(3).dropLast(1)
                    return SymbolSpecTag(label: "IO (\(inner))", tone: .neutral)
                }
                return SymbolSpecTag(label: token.replacingOccurrences(of: "_", with: " "), tone: .neutral)
        }
    }

    static func shortKindLabel(for kind: String) -> String {
        switch kind {
            case "function", "method": "fun"
            case "initializer": "init"
            case "constant": "let"
            case "native fun": "native"
            case "linear struct": "linear"
            case "local struct": "local"
            case "global actor": "actor"
            default: kind
        }
    }
}
