/// Pure-`al` self-host verification of lexical scoping: a name declared inside an `if`, a loop body, a `switch` arm or
/// a nested block ends with that scope and never replaces an outer binding of the same name.
proven mod compiler.tests.sh26_nested_scopes

pub fun shadowedParameter(_ v: i64) -> i64 {
    if v > 0 {
        let v: i64 = 9
        let unused: i64 = v
    }
    v
}

suite "Nested scopes keep outer bindings" {
    test "a declaration in a nested scope never replaces the outer binding" {
        let v: i64 = 1
        if v > 0 {
            let v: i64 = 7
            expect(v == 7)
        }
        var total: i64 = 0
        for i in 0..2 {
            let v: i64 = 5
            total = total +% v +% i
        }
        switch total {
            case 11 {
                let v: i64 = 4
                total = total +% v
            }
            default { }
        }
        var n: i64 = 0
        for n < 1 limit 4 {
            let v: i64 = 8
            n = n +% v
        }
        expect(v == 1 && total == 15 && n == 8 && shadowedParameter(3) == 3)
    }
}
