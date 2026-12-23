/// Phase 34 E2E Regression Suite — Raw String Formatter Preservation (`#"..."#`),
/// Extended Compile-Time Reflection (`reflect.{sizeOf,alignOf,hasField,caseCount,isLinear,isActor,isValueType}`),
/// Tightened `@budget(maxHeapAllocs)` (`Span(capacity:)`), and Non-Class Object Types (`Box<T>`, `ObjectPool<T>`).
proven mod al.compiler.tests.sh46_phase34_fmt_reflect_objects

use al.std.core.box
use al.std.core.object_pool

pub packed struct PacketFrame {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
}

pub linear struct SessionLease {
    pub let id: u64
    pub consuming fun release() { let _ = self.id }
}

pub actor GatewayCounter {
    pub var hits: u64
    pub mutating fun bump() -> u64 {
        self.hits +%= 1
        self.hits
    }
}

pub enum RouteKind {
    case health
    case ingress
    case telemetry
}

#assert(reflect.sizeOf(u8) == 1)
#assert(reflect.sizeOf(f64) == 8)
#assert(reflect.sizeOf(Span<u8>) == 16)
#assert(reflect.alignOf(Span<u8>) == 8)
#assert(reflect.sizeOf(PacketFrame) == 6)
#assert(reflect.alignOf(PacketFrame) == 1)
#assert(reflect.hasField(PacketFrame, "streamId"))
#assert(!reflect.hasField(PacketFrame, "missing"))
#assert(reflect.caseCount(RouteKind) == 3)
#assert(reflect.isLinear(SessionLease))
#assert(!reflect.isLinear(PacketFrame))
#assert(reflect.isActor(GatewayCounter))
#assert(reflect.isValueType(PacketFrame))
#assert(reflect.isValueType(RouteKind))
#assert(!reflect.isValueType(GatewayCounter))

test "Phase 34: raw string JSON preserved by formatter, Box<T>, ObjectPool<T> & reflection gates" {
    let rawJson: Span<u8> = #"{"a":1,"b":2,"c":[3,4]}"#
    expect(rawJson.count == 23 && rawJson[6] == ',' && rawJson[7] == '"')

    var boxed = Box<u64>.create(77)
    expect(boxed.isValid() && boxed.get() == 77)
    boxed.set(88)
    expect(boxed.take() == 88)

    var pool = ObjectPool<u64>.create(capacity: 4)
    let h1: ObjectHandle = pool.insert(101)
    let h2: ObjectHandle = pool.insert(202)
    expect(pool.isLive(h1) && pool.getOr(h1, fallback: 0) == 101 && pool.getOr(h2, fallback: 0) == 202)
    expect(pool.remove(h1) && !pool.isLive(h1))
    let h3: ObjectHandle = pool.insert(303)
    expect(!pool.isLive(h1) && pool.isLive(h3) && pool.getOr(h3, fallback: 0) == 303)
    pool.release()
}
