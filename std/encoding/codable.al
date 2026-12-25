/// Swift-style `Codable`, `Encodable`, and `Decodable` umbrella module (`proven`, zero-allocation fast paths).
///
/// Importing `al.std.encoding.codable` brings all zero-allocation format codecs and coding primitives into scope
/// for compiler-synthesized `: Codable`, `: Encodable`, `: Decodable` (and `@derive(Codable)`) types:
/// - `CodingError`, `CodingSlice`, `ScalarCodec`
/// - `JSONEncoder`, `JSONKeyedEncoder`, `JSONDecoder`, `JSONCodec`
/// - `ProtoEncoder`, `ProtoStream`, `ProtoDecoder`, `ProtoCodec`
/// - `TOMLEncoder`, `TOMLDecoder`, `TOML`
/// - `YAMLEncoder`, `YAMLDecoder`, `YAML`
proven mod al.std.encoding.codable

use al.std.core.protocols
use al.std.encoding.json.codable
use al.std.encoding.json.codec
use al.std.encoding.protobuf.codable
use al.std.encoding.protobuf.codec
use al.std.encoding.scalar_codec
use al.std.encoding.toml
use al.std.encoding.toml_codec
use al.std.encoding.yaml
use al.std.encoding.yaml_codec
