/// Adversarial soundness fixture #151: cross-module call to `IO.println` (`effects io.stdio`)
/// without declaring `effects io.stdio` MUST fail `al verify --auto`.
proven mod fixtures.verify.reject.cross_module_io_undeclared

use al.std.io.stdio

pub fun sneakyLog(_ x: u64) -> u64 {
    IO.println("undeclared cross-module io.stdio")
    x
}
