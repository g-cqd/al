// stdin: "<document hex>\t<pointer hex>" per line -> "missing" | "invalid-pointer" | "parse-error" | "null" | "bool:true" | "int:<n>" | "number" | "string:<hex>" | "object:<n>" | "array:<n>"
import AemiJSON
import AemiJSONCore
import Foundation

func unhex(_ s: Substring) -> [UInt8] {
    var out: [UInt8] = []
    var i = s.startIndex
    while i < s.endIndex {
        let j = s.index(i, offsetBy: 2)
        out.append(UInt8(s[i ..< j], radix: 16) ?? 0)
        i = j
    }
    return out
}
while let line = readLine(strippingNewline: true) {
    let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
    let bytes = unhex(parts[0])
    guard let doc = try? AemiJSON.parse(bytes) else {
        print("parse-error")
        continue
    }
    let pointerText = String(decoding: unhex(parts[1]), as: UTF8.self)
    guard let pointer = try? JSONPointer(pointerText) else {
        print("invalid-pointer")
        continue
    }
    let node = doc.root[pointer: pointer]
    if !node.exists {
        print("missing")
    } else if node.isNull {
        print("null")
    } else if let b = node.bool {
        print("bool:\(b)")
    } else if node.isObject {
        print("object:\(node.count)")
    } else if node.isArray {
        print("array:\(node.count)")
    } else if let s = node.string {
        print("string:" + s.utf8.map { String(format: "%02x", $0) }.joined())
    } else if let i = node.int {
        print("int:\(i)")
    } else {
        print("number")
    }
}
