/// Semantic umbrella module for `al.std.data` — Arrow-aligned columnar `Table`, vectorized SIMD `CsvTable`,
/// HashDoS-resistant `TableOps` (`filter`, `select`, `sortBy`, `groupBy`, `innerJoin`), and XSS/ANSI-proof `Plot`.
proven mod al.std.data

use al.std.data.column
use al.std.data.csv_table
use al.std.data.plot
use al.std.data.table
use al.std.data.table_ops
