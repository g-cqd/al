/// Negative fixture: ownership checker runs inside `test` blocks (SR-23), catching linear leaks in tests.
proven mod fixtures.verify.reject.linear_leak_inside_test_block

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

test "linear leak inside test block must be rejected" {
    let t = Token(id: 1)
    expect(t.id == 1)
}
