# gpu/kernels.al · Source · al

> Syntax-highlighted source code for al.std.gpu.kernels (gpu/kernels.al) with line anchors.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. gpu/kernels.al

SOURCE · al.std.gpu.kernels

## gpu/kernels.al

[← Back to al.std.gpu.kernels API](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al)

| [1](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L1) |

mod al.std.gpu.kernels

 |
| [2](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L3) |

/// Scalar reference specifications for Apple Silicon Metal compute kernels.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L4) |

pub struct GpuKernels {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L5) |

    /// Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).

 |
| [6](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L6) |

    target(scalar)

 |
| [7](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L7) |

    pub fun vec_add_u32(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)

 |
| [8](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L8) |

    spec {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L9) |

        requires a.len == b.len

 |
| [10](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L10) |

        requires out.len == a.len

 |
| [11](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L11) |

    } {

 |
| [12](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L12) |

        for i in 0..a.len {

 |
| [13](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L13) |

            out[i] = a[i] +% b[i]

 |
| [14](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L14) |

        }

 |
| [15](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L15) |

    }

 |
| [16](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L16) | |
| [17](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L17) |

    /// Fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).

 |
| [18](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L18) |

    target(scalar)

 |
| [19](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L19) |

    pub fun fma_u32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, mut out: Span<u32>)

 |
| [20](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L20) |

    spec {

 |
| [21](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L21) |

        requires a.len == b.len

 |
| [22](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L22) |

        requires out.len == a.len

 |
| [23](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L23) |

    } {

 |
| [24](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L24) |

        for i in 0..a.len {

 |
| [25](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L25) |

            out[i] = (a[i] *% scale) +% b[i]

 |
| [26](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L26) |

        }

 |
| [27](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L27) |

    }

 |
| [28](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L28) |

}

 |
| [29](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L29) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
