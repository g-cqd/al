---
id: J-009
date: 2026-12-20
title: Wave 3 & Wave 4.1 — RegionSlab, GenMC ARMv8, Direct AlEmitWasm, Faial/FloatLib & TPDE ARM64
kind: milestone
phase: W4
status: shipped
commits: 9a95f75, 9d5132d, 0c8699a, f305f35, dbd88ac
studies: S-09, S-14, S-15, S-16, S-17, S-18
summary: Landed StarMalloc+DisLog RegionSlab, GenMC ARMv8 weak-memory checker, Foundation-free AlEmitWasm (RichWasm WIT + seam funcref), Faial GPU + FloatLib intervals, and TPDE ARM64 MAP_JIT.
---

## Context & Decision
Completed all four Wave 3 pillars and Wave 4.1 to close `al`'s cross-platform systems envelope across native ARM64, hardened region memory, weak-memory concurrency, WebAssembly Component Model, Metal GPU compute, and sub-15ms single-pass JIT/hot-reload execution — leaving Wave 4.2 (`t261`: effectful e-graphs & AArch64 LLVM translation validation) and first-class tuples (`t244`) as the next active frontier.

## Evidence & Measurements
- `9a95f75`: `std/mem/region_slab.al` — StarMalloc+DisLog hardened `RegionSlab` allocator with linear `SlabToken` ownership and secret zero-on-free.
- `9d5132d`: `Sources/AlVerify/ARMv8WeakMemoryChecker.swift` + `WeakMemoryModel.swift` — GenMC-style stateless ARMv8/RC11 execution-graph model checker (`ARMv8WeakMemoryTests`).
- `0c8699a`: `Sources/AlEmitWasm/` — Direct Foundation-free `wasm32` binary + RichWasm capability-safe WIT manifest + `call_indirect` `seam` hot-reload backend (`AlEmitWasmTests`).
- `f305f35`: `Sources/AlEmitMetal/FaialGPURaceChecker.swift` + `Sources/AlVerify/FloatErrorBounds.swift` — Faial compositional GPU race/barrier checking and FloatLib/VCFloat2 floating-point error intervals.
- `dbd88ac`: `Sources/AlLink/TPDEArm64Backend.swift` + `Sources/AlPackage/IncrementalQueryEngine.swift` — TPDE single-pass ARM64 `MAP_JIT` backend, hybrid specialization, and verifying-trace incremental query engine.
