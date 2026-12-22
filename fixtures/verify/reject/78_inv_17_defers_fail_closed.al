/// Negative fixture: 17 `defer` blocks exceed `InvariantVerifier`'s 16-defer stack cap and fail closed (SR-15).
proven mod fixtures.verify.reject.inv_17_defers_fail_closed

pub struct DeferFlood {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        DeferFlood(n: 0)
    }

    pub mutating fun flood() {
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        defer { self.n = 0 }
        self.n = 1
    }
}
