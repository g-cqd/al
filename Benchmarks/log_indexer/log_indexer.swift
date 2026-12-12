import Foundation

@inline(never)
func countNewlinesSwift(_ buf: UnsafeBufferPointer<UInt8>) -> Int {
    var total = 0
    for i in 0 ..< buf.count where buf[i] == 10 {
        total &+= 1
    }
    return total
}

let n = 64 * 1024 * 1024
var data = [UInt8](repeating: 0, count: n)
for i in 0 ..< n {
    data[i] = (i % 64 == 63) ? 10 : UInt8(97 + (i % 26))
}
var samples: [UInt64] = []
var lines = 0
data.withUnsafeBufferPointer { ptr in
    lines = countNewlinesSwift(ptr)
    for _ in 0 ..< 7 {
        let t0 = DispatchTime.now().uptimeNanoseconds
        lines = countNewlinesSwift(ptr)
        samples.append(DispatchTime.now().uptimeNanoseconds - t0)
    }
}
samples.sort()
let ns = Double(samples[3])
print(String(format: "Swift : lines=%d  median=%.3f ms  throughput=%.2f GB/s", lines, ns / 1e6, Double(n) / ns))
