/// Semantic umbrella module for `al.std.core` — exposes core protocols, numeric lattice, errors,
/// literals, arenas, `Box<T>`, `ObjectPool<T>`, `RegionSlab`, MSHR 8-way `BatchLookup`, `EytzingerSearch`,
/// `RadixRangeSearch`, `SuccinctSparse64`, and `NichePackedU32`.
proven mod al.std.core

use al.std.core.arena
use al.std.core.batch_lookup
use al.std.core.box
use al.std.core.byte_writer
use al.std.core.bytes
use al.std.core.endian
use al.std.core.error
use al.std.core.eytzinger
use al.std.core.floating_point
use al.std.core.functional
use al.std.core.literals
use al.std.core.niche_pack
use al.std.core.numeric
use al.std.core.object_pool
use al.std.core.ops
use al.std.core.protocols
use al.std.core.radix_search
use al.std.core.range
use al.std.core.region_slab
use al.std.core.search
use al.std.core.shared
use al.std.core.spectre
use al.std.core.succinct_sparse
