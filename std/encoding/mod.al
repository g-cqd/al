/// Semantic umbrella module for `al.std.encoding` — exposes unified `StructuredView`/`StructuredMut`
/// (`view`, `pointer`, `query`, `span_patch`), `JSON`, `Plist`, `Protobuf`, `TOML`, `YAML`,
/// `KDL`, `FrontMatter`, `ConfigLines`, `CSV`, `Base64`, `Binary` (`VerifiedView`), and `LEB128`
/// (S-expression / Lisp parsing & printing live canonically in `al.std.lisp`).
proven mod al.std.encoding

use al.std.encoding.base64
use al.std.encoding.binary
use al.std.encoding.codable
use al.std.encoding.config_codec
use al.std.encoding.config_lines
use al.std.encoding.csv
use al.std.encoding.front_matter
use al.std.encoding.json
use al.std.encoding.kdl
use al.std.encoding.leb128
use al.std.encoding.plist
use al.std.encoding.pointer
use al.std.encoding.pow10_table
use al.std.encoding.protobuf
use al.std.encoding.query
use al.std.encoding.scalar_codec
use al.std.encoding.span_patch
use al.std.encoding.toml
use al.std.encoding.toml_codec
use al.std.encoding.view
use al.std.encoding.yaml
use al.std.encoding.yaml_codec
