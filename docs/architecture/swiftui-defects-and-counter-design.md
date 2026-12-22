# 01 — SwiftUI Defects & Pain Points (2019–2026) and the `al-ui` Counter-Design

> Scope: an evidence-backed audit of SwiftUI's architectural defects as documented by Apple itself
> (WWDC sessions, DocC), by advanced community investigators (objc.io, Rens Breur, SwiftUI Lab,
> Fatbobman, Airbnb Engineering, OpenSwiftUI/OpenAttributeGraph reverse-engineering), and by direct
> inspection of the shipping binaries on this machine (macOS 27.2.1, Xcode 27.2, `dyld_info`).
> For every defect we state the **concrete counter-design** implemented in `al-ui` (pure `al`) and which
> part of it is **eliminated at compile time** by `al` (`FormalSAT` QF_BV proofs, `linear` types,
> typed `throws(E)`, explicit effects, SoA data layout).

## Evidence legend

| Tag | Meaning |
| --- | --- |
| **[A]** | Apple primary source (WWDC transcript or DocC page), fetched during this audit |
| **[C]** | Community technical article, fetched during this audit |
| **[S]** | Direct SDK header / exported-symbol inspection on this machine (`dyld_info -exports/-imports`) |
| **[K]** | Widely reported developer diagnostic (console text / compiler error) — quoted verbatim, not tied to one URL |

### Sources (all fetched for this document)

1. [A] *Demystify SwiftUI*, WWDC21 — <https://developer.apple.com/videos/play/wwdc2021/10022/>
2. [A] *Demystify SwiftUI performance*, WWDC23 — <https://developer.apple.com/videos/play/wwdc2023/10160/>
3. [A] *Discover Observation in SwiftUI*, WWDC23 — <https://developer.apple.com/videos/play/wwdc2023/10149/>
4. [A] *Compose custom layouts with SwiftUI*, WWDC22 — <https://developer.apple.com/videos/play/wwdc2022/10056/>
5. [A] *Animate with springs*, WWDC23 — <https://developer.apple.com/videos/play/wwdc2023/10158/>
6. [A] DocC: `StateObject`, `EnvironmentObject`, `ViewThatFits`, `GeometryReader`, `Layout`, `drawingGroup(opaque:colorMode:)`, `onScrollGeometryChange(for:of:action:)` (iOS 18 / macOS 15)
7. [C] Rens Breur, *Untangling the AttributeGraph* (2024) — <https://rensbr.eu/blog/swiftui-attribute-graph/>
8. [C] Rens Breur, *The SwiftUI render loop* (2022) — <https://rensbr.eu/blog/swiftui-render-loop/>
9. [C] Rens Breur, *SwiftUI's diffing algorithm* (2022) — <https://rensbr.eu/blog/swiftui-diffing/>
10. [C] Airbnb Engineering, *Understanding and improving SwiftUI performance* — <https://medium.com/airbnb-engineering/understanding-and-improving-swiftui-performance-37b77ac61896>
11. [C] objc.io, *How an HStack Lays out Its Children* (2020) — <https://www.objc.io/blog/2020/11/10/hstacks-child-ordering/>
12. [C] SwiftUI Lab, *GeometryReader to the Rescue* — <https://swiftui-lab.com/geometryreader-to-the-rescue/>; *Communicating with the View Tree (Part 1)* — <https://swiftui-lab.com/communicating-with-the-view-tree-part-1/>
13. [C] Fatbobman, *List or LazyVStack* (2024) — <https://fatbobman.com/en/posts/list-or-lazyvstack/>; *Tips and Considerations for Using Lazy Containers* (2024) — <https://fatbobman.com/en/posts/tips-and-considerations-for-using-lazy-containers-in-swiftui/>
14. [C] Hacking with Swift, *How to use @EnvironmentObject* — <https://www.hackingwithswift.com/quick-start/swiftui/how-to-use-environmentobject-to-share-data-between-views>
15. [C] OpenAttributeGraph (open-source reimplementation of `AttributeGraph`) — <https://github.com/OpenSwiftUIProject/OpenAttributeGraph>; OpenSwiftUI — <https://github.com/OpenSwiftUIProject/OpenSwiftUI>
16. [C] ViewInspector — <https://github.com/nalexn/ViewInspector>; swift-snapshot-testing — <https://github.com/pointfreeco/swift-snapshot-testing>
17. [C] Swift Forums, *The compiler is unable to type-check this expression in reasonable time* — <https://forums.swift.org/t/the-compiler-is-unable-to-type-check-this-expression-in-reasonable-time/79726>
18. [S] `dyld_info -imports /System/Library/Frameworks/SwiftUICore.framework/SwiftUICore` (3,935 imports: 123 `AG*`, 173 `RB*`, 85 `CT*`, 48 `CA*`), `dyld_info -exports` of `AttributeGraph.framework`, `RenderBox.framework`, `QuartzCore.framework`

---

## 1. Reactive Graph & Invalidation (`AttributeGraph` / `AG::Graph`)

### 1.1 Opaque black-box dependency tracking
* **Evidence.** SwiftUI delegates all dependency tracking to the private `AttributeGraph` framework [C7]. On this machine `SwiftUICore` imports **123 `AG*` symbols** (`AGGraphCreate`, `AGGraphSetNeedsUpdate`, `AGGraphInvalidateValue`, `AGSubgraphCreate`, `AGGraphSetTrace`, …) [S18]. Apple's own guidance for understanding *why* a body ran is `Self._printChanges()`, described as "a debugging-only facility that gives a best-effort explanation of why SwiftUI requested a view's body" [A2]. Rens Breur had to locate `AG::Graph::print()` via `nm`, read registers in LLDB, and call the symbol by address to see the graph at all [C7].
* **Root cause.** The graph is a private C++ object with no public introspection; dependencies are discovered implicitly by *executing* `body` and recording reads (Observation "tracks all access to properties used from 'Observable' types" during `body` [A3]).
* **`al-ui` counter-design (`src/signals.al`).** The reactive graph is a **public, flat SoA arena** (`SignalGraph`: `value[]`, `version[]`, `rank[]`, `op[]`, `dep_a[]`, `dep_b[]`, `dirty[]`, `recompute_count[]`). Every edge is created explicitly (`derive2(op, a, b)`), every node has an inspectable **rank** (topological height) and **version epoch**, and tests assert *exact* recomputation counts — `_printChanges()` archaeology becomes a unit-test assertion.
* **Compile-time elimination.** `FormalSAT` proves the rank invariant used for ordering (`SignalGraph.rank_after(a, b)` ensures `result > a && result > b`) and the slot/edge bounds of every accessor.

### 1.2 Over-invalidation and `body` re-evaluation storms
* **Evidence.** Before Observation, any `@Published` change invalidated every view observing the `ObservableObject`; Apple presents `@Observable` as the fix because the view "won't be invalidated because that property isn't part of the tracked properties" [A3]. Airbnb reports that SwiftUI's default diffing is reflection-based over stored properties, that "most closures cannot be compared reliably", and that unnecessary body evaluations accumulated into "a large amount of unnecessary work happening on every screen update" — fixed only by hand-written `Equatable` conformances [C10]. Apple's WWDC23 performance session spends a chapter on removing accidental dependencies [A2].
* **Root cause.** Invalidation granularity is the *view body*, and equality of view values is decided by runtime reflection (POD `memcmp` or `Equatable` when available, closures by identity) [C9][C10].
* **Counter-design.** Signals are **scalar slots**, derived nodes recompute only when a dependency's *version* changed, and an **equality cut-off** stops propagation when a recomputed value is bit-identical (`SignalGraph.commit` returns the exact number of recomputations). View nodes bind to individual signal slots, so invalidation granularity is a single field, never a whole body. Closures are never compared: derivations are data (`op` codes), not opaque closures.
* **Compile-time elimination.** Because derivations are op-codes over fixed-width integers, `FormalSAT` checks overflow freedom of every op (`SignalOp.apply` is total and proven), so "recompute produced a trap" is impossible.

### 1.3 No static cycle detection
* **Evidence.** "The attribute graph is a directed graph, and it doesn't contain any cycles" [C7] — but this is enforced *at runtime*; developers see console diagnostics such as `AttributeGraph: cycle detected through attribute <N>` [K] when preferences/geometry feed back into state.
* **Counter-design.** A derived node may only depend on nodes that **already exist**, and its rank is `1 + max(rank(deps))`. `SignalGraph.add_edge` rejects any edge where `rank(from) >= rank(to)` with `throw SignalError.cycle_rejected` (typed `throws(SignalError)`). Cycles are therefore *unrepresentable*, deterministically, at edge-creation time — not discovered at frame time.
* **Compile-time elimination.** Typed `throws(SignalError)` makes the caller handle the rejection (no silent console log); the rank monotonicity lemma is a `FormalSAT` `ensures`.

### 1.4 No fine-grained slot updates; `@Observable` granularity & `MainActor` contention
* **Evidence.** Observation tracks *property access during `body`* [A3]; collections inside an observable model are tracked as a single property, and all of SwiftUI's update machinery is `@MainActor` (`StateObject` is declared `@MainActor @frozen @propertyWrapper` [A6]).
* **Counter-design.** SoA slots give **per-element** granularity (a 100k-row list binds row *i* to slot *i*), and the graph is a plain value-owned arena — no global actor. Propagation is a bucket sweep by rank (`O(dirty)`), deterministic and single-threaded per frame; off-main producers hand values over with explicit `set(slot, value)` transactions.

---

## 2. Identity & Structural Diffing Cliffs

### 2.1 `_ConditionalContent` destroys state on `if/else`
* **Evidence.** Apple: an `if` statement is "translated into a `_ConditionalContent` view, which is generic over its true and false content"; the branches have distinct identities, and Apple recommends "inert modifiers" instead of branches to preserve identity [A1]. Fatbobman documents that a top-level `_ConditionalContent` "can break lazy loading" inside `List` [C13].
* **Counter-design (`src/tree.al`).** Identity is an explicit `(parent, key)` pair stored in the `NodeArena` (`key[]` column). Structural identity is `key = Tree.structural_key(kind, position)`; a conditional is just a *visibility flag* on a stable slot unless the author opts into replacement. `Reconciler.reconcile` reuses slots by key across frames, so branch flips never destroy state stored in other slots.
* **Compile-time elimination.** Handles are `(slot, generation)` packed in a `u64`; `FormalSAT` proves `Handle.pack`/`slot`/`gen` round-trip, so a stale handle can never alias a reused slot (`NodeArena.is_live` compares generations).

### 2.2 `AnyView` type erasure destroys identity and performance
* **Evidence.** Apple calls `AnyView` the "evil nemesis" of structural identity [A1]; Rens Breur notes that with `AnyView` "the type of the content … changes", forcing a full replace [C9].
* **Counter-design.** There are no generic view types to erase: every node is a row in the arena with a `kind: u8` tag. Heterogeneous children are the default and cost nothing; identity never depends on a static type.

### 2.3 `ForEach` O(N) identification and unstable IDs
* **Evidence.** "Identification performance is important because identifiers are gathered often, especially for lists and tables"; "the row count … is equal to the number of elements multiplied by the number of views produced for each element"; an inline filter "is linear over the collection" [A2]. Apple warns that indices and random identifiers "are not a stable form of identity" [A1].
* **Counter-design.** `Reconciler` matches children through an open-addressing **key → slot hash index** (`O(1)` expected per child, `O(k)` per reconcile of `k` children). Virtualized lists never enumerate the collection: `VirtualWindow.visible_range(offset, viewport, row_extent, count)` is **O(1)** and only the visible window (plus overscan) is reconciled.
* **Compile-time elimination.** The hash probe index is proven in-bounds (`KeyIndex.slot_for` ensures `result <= mask`), and the window arithmetic is proven to satisfy `first <= last <= count` with no overflow.

### 2.4 `.id(...)` nukes scroll / focus / animation state
* **Evidence.** Fatbobman: "The Impact of the id Modifier on List's Lazy Loading Mechanism" — applying `.id` forces eager construction and identity reset [C13]; Apple's `StateObject` docs: SwiftUI "does create a new instance if the identity of a view changes" [A6].
* **Counter-design.** Scroll offset, focus and animation tracks are **not owned by view identity**: they live in their own arenas (`ScrollState`, `FocusRing`, `AnimationTracks`) keyed by node handle *and* migrated by the reconciler when a key moves. Resetting a subtree is an explicit `Reconciler.reset_subtree(handle)` call, never a side effect of a modifier.

---

## 3. Layout System Limitations

### 3.1 Two-pass proposal/size limits; `HStack` puzzles
* **Evidence.** objc.io reverse-engineers `HStack` child ordering: flexibility-sorted proposals that make behaviour "hard to reason about without a deeper understanding of the underlying implementation" [C11]. The `Layout` protocol exposes `sizeThatFits` + `placeSubviews`, and to measure flexibility you "make multiple measurements using special proposals for minimum, maximum, and ideal sizes" [A4].
* **Counter-design (`src/layout.al`).** A **single-pass constraint-down / size-up** engine (`Constraints{min_w,max_w,min_h,max_h}` in 26.6 fixed-point). Each node is measured **exactly once per pass**; stacks lay out inflexible children first, then distribute the remainder to `Spacer`/flex children by weight. No speculative probing.
* **Compile-time elimination.** `FormalSAT` proves `Constraints.constrain` returns sizes inside `[min, max]`, that all sizes are non-negative, and that the recursion is bounded by `MAX_DEPTH` (`requires depth <= 64`).

### 3.2 `GeometryReader` greedy sizing trap
* **Evidence.** DocC: "This view returns a flexible preferred size to its parent layout" [A6]. SwiftUI Lab: "Because GeometryReader needs to offer all the space available to its child, it first needs to expand to occupy as much as possible" [C12]. Apple positions the `Layout` protocol as the fix for what people "tried to use geometry reader for" [A4].
* **Counter-design.** Geometry is not a view. After layout, every node's frame is in the `frame_x/y/w/h[]` columns and is read directly (`Layout.frame_of(handle)`), with zero effect on sizing.

### 3.3 `PreferenceKey` multi-frame feedback loops
* **Evidence.** SwiftUI Lab: "You risk getting stuck in a recursive loop, if the ancestor reacts to changes in the layout of a child, and the child reacts to the changes of the ancestor" [C12]. Rens Breur shows preference values as dedicated graph nodes that, when they feed state, require another update [C7][C8]. Console: `Bound preference … tried to update multiple times per frame.` [K]
* **Counter-design.** Data flows strictly **one way per frame**: `signals → reconcile → layout → paint`. Layout cannot write signals. Measurements needed by ancestors are part of the measure return value (size-up), so there is no channel through which a child's geometry can re-enter state in the same frame.
* **Compile-time elimination.** Effects: layout functions are pure (`total`, no `io`/`alloc` capability), so they *cannot* call `SignalGraph.set`; this is enforced by the checker, not by convention.

### 3.4 `Layout` protocol heap overhead
* **Evidence.** The `Layout` API passes `Subviews` proxies and an `inout` cache that "you could use to share the results of intermediate calculations across method calls" [A4] — caching is the author's problem.
* **Counter-design.** Layout state lives in pre-allocated SoA columns; a frame allocates nothing (`RawBuf` columns are allocated once at arena creation).

### 3.5 `ViewThatFits` exponential probing
* **Evidence.** "ViewThatFits evaluates its child views in the order you provide them … It selects the first child whose ideal size on the constrained axes fits" [A6] — each candidate is fully measured; nested `ViewThatFits` multiply.
* **Counter-design.** `Fits` nodes compare **intrinsic widths computed once bottom-up** (`intrinsic_w[]`) against the incoming max constraint: `O(children)` comparisons, no re-measure.

### 3.6 Text measurement and baseline discrepancies
* **Evidence.** SwiftUI text measurement is CoreText (`CTLineGetTypographicBounds`, `CTLineCreateTruncatedLine`, `CTRunGetPositions` are among the 85 `CT*` imports of `SwiftUICore`) [S18]; results depend on the system font stack and are not reproducible headlessly.
* **Counter-design (`src/font.al`).** Pure-`al` `sfnt` parsing (`head/maxp/hhea/hmtx/cmap 4+12/kern/loca/glyf`), integer 26.6 advance accumulation, deterministic greedy line breaking and exact ascent/descent/line-gap baselines from `hhea`. The same bytes produce the same layout on every machine and in CI.
* **Compile-time elimination.** Every big-endian read is guarded and proven (`Sfnt.u16_at` requires `off + 2 <= len`); malformed fonts produce `throw FontError.*` instead of reading out of bounds.

---

## 4. State, Environment & Navigation Footguns

### 4.1 `@StateObject` vs `@ObservedObject` initialisation traps
* **Evidence.** DocC: "SwiftUI creates a new instance of the model object only once during the lifetime of the container … later changes to the view's name input have no effect", and "Use caution when doing this" [A6].
* **Counter-design.** State is never hidden inside a view initializer. A component receives explicit slot handles; creating state is an explicit `SignalGraph.source(initial)` call whose lifetime is the arena's — there is no autoclosure that silently runs once.

### 4.2 `@Environment` / `@EnvironmentObject` runtime crashes
* **Evidence.** "Environment objects *must* be supplied by an ancestor view – if SwiftUI can't find an environment object of the correct type you'll get a crash" [C14]; DocC only says "be sure to set a corresponding model object on an ancestor view" [A6].
* **Counter-design.** Environment values are **explicit parameters / capability structs** threaded through builder calls (`Env` struct with theme, font, scale). A missing dependency is a missing argument — a **compile error**.
* **Compile-time elimination.** Missing values cannot type-check; there is no dictionary lookup that can fail at runtime.

### 4.3 `NavigationStack` / `NavigationPath` state loss
* **Evidence.** [K] Widely reported: path resets when a parent re-renders and recreates the stack, and type-erased `NavigationPath` cannot be inspected element-wise without `Codable` round-trips.
* **Counter-design.** Navigation is a plain SoA stack of route ids in a signal-backed array owned by the app; screens are keyed subtrees (`key = route id`) so pushing/popping is a reconciliation of keys, and state in surviving screens is preserved by construction (§2).

### 4.4 Sheet / popover / alert presentation races
* **Evidence.** [K] "Attempt to present … which is already presenting" and dropped presentations when two `isPresented` bindings flip in the same transaction.
* **Counter-design.** Presentation is a **single overlay layer** with a queue in the input/focus arena; a presentation is a node in the tree with z-order above content, so ordering is deterministic and testable headlessly.

---

## 5. Performance & Scrolling Cliffs

### 5.1 `List` / `LazyVStack` cell reuse & memory at 10k–100k rows
* **Evidence.** `List` was built on `UITableView` (iOS 13–15) then `UICollectionView` (iOS 16+) [C13]. Lazy containers only retain the *top-level* state of `ForEach` subviews, and certain state types' memory "is not released promptly" [C13]. Identity gathering is O(N) unless content is a constant number of rows [A2].
* **Counter-design.** `VirtualWindow` + a **fixed-size row pool**: the arena holds `pool_size` row subtrees; `VirtualWindow.visible_range` is O(1); row *i* maps to pool slot `i mod pool_size`. Memory is `O(viewport)`, independent of the 100,000-row data count (tested in `examples/counter_and_list_app.al`).

### 5.2 `TextEditor` large-document collapse
* **Evidence.** [K] `TextEditor` re-lays out the whole `NSTextStorage`-backed string on edits; large documents stall typing.
* **Counter-design.** Text runs are measured per paragraph/word into width arrays; line breaking is `O(words in paragraph)`, and only paragraphs whose signal version changed are re-broken (version epochs, §1).

### 5.3 No synchronous scroll offset / velocity / physics control
* **Evidence.** A public scroll-geometry observer only arrived with `onScrollGeometryChange(for:of:action:)` in iOS 18 / macOS 15 [A6]; it is asynchronous (action closure) and exposes no physics parameters.
* **Counter-design (`src/input.al`).** `ScrollPhysics` is a pure value type: offset, velocity, rubber-band (`c = 0.55` UIScrollView-style formula), exponential inertial decay and a critically-damped spring back into bounds — stepped synchronously with a deterministic `dt` and readable at any time.

### 5.4 `Animatable` vs `CAAnimation` interruption desync & frame drops
* **Evidence.** Apple: springs preserve velocity on retarget — "a spring animation uses the velocity it had when it was retargeted as the initial velocity towards its new destination" [A5]. SwiftUI's own spring implementation lives in-process, but platform-backed animations (`CASpringAnimation`, `CAMatchMoveAnimation`, `CAPresentationModifier` — all imported by `SwiftUICore` [S18]) run in the render server, so in-process state and render-server state can disagree when interrupted.
* **Counter-design (`src/animation.al`).** One **closed-form analytical spring** (under/critically/over-damped) evaluated in-process at the frame's target timestamp; `Spring.retarget` carries `(x, v)` continuously. Nothing runs in another process; the display list for frame *n* is a pure function of `(state, t_n)` and is therefore replayable in tests.

---

## 6. Cross-Platform & Developer-Experience Failures

### 6.1 Focus / first-responder chaos (macOS vs iOS)
* **Evidence.** [K] `@FocusState` interacts with AppKit's `NSResponder` chain and UIKit's `UIFocusSystem`; key-view loops and focus rings differ by platform and break inside `NSViewRepresentable`.
* **Counter-design.** `FocusRing` is a pure-`al` ordered list of focusable node handles (tree pre-order, optional explicit order), with `next/prev` wrap-around and identical semantics on both platforms; the OS only delivers raw key events.

### 6.2 Menu bar / multi-window / keyboard-shortcut mismatches
* **Counter-design.** Shortcuts are entries in a pure-`al` key-binding table matched against normalized `KeyEvent{code, mods}`; the platform shim only translates `NSEvent.keyCode/modifierFlags` or `UIKey` into that struct.

### 6.3 AppKit/UIKit representable bugs
* **Counter-design.** There is no representable bridge because there is no host view hierarchy: the framework draws every pixel into one `CAMetalLayer` drawable.

### 6.4 Type-checker timeouts on nested `@ViewBuilder`
* **Evidence.** Swift: "The compiler is unable to type-check this expression in reasonable time; try breaking up the expression into distinct sub-expressions" [C17] — a direct consequence of overload resolution over deeply nested generic result-builder expressions.
* **Counter-design (`src/ui.al`).** The builder is a **non-generic, statement-based streaming API** (`ui.vstack(...)`, `ui.text(...)`, `ui.end()`) that appends rows to the arena. `al` forbids type-based overloading and type-checks in linear time, so nesting depth never affects compile time.

### 6.5 No fast headless deterministic tests
* **Evidence.** Inspection libraries walk SwiftUI values "at runtime" through "the official Swift reflection API" [C16]; snapshot tests render through a simulator/host ("all from a single simulator") [C16].
* **Counter-design.** Every stage is a pure function over arenas: layout, display list, the **software rasterizer** (`Raster.render` → RGBA8 framebuffer → FNV-1a hash) and the spring timeline run inside `al test` in microseconds, and the *same* display list is rendered by the Metal pipeline and compared pixel-by-pixel against the software rasterizer on Apple Silicon.

---

## 7. Summary matrix — what `al` eliminates at compile time

| SwiftUI defect | `al-ui` mechanism | Compile-time guarantee (`al`) |
| --- | --- | --- |
| Opaque AG graph, over-invalidation | Explicit SoA `SignalGraph`, version epochs, equality cut-off | `FormalSAT`: rank monotonicity, slot bounds, op overflow-freedom |
| Runtime cycle detection | Rank-ordered edges, `throws(SignalError.cycle_rejected)` | Typed `throws` forces handling; rank lemma proven |
| `_ConditionalContent` / `AnyView` / `.id` resets | `(slot, gen)` handles + key index reconciler | `FormalSAT`: handle pack/unpack round-trip, probe index in bounds |
| `ForEach` O(N) / lazy list memory | O(1) `VirtualWindow`, fixed row pool | `FormalSAT`: `first <= last <= count`, no overflow |
| Multi-pass layout, `GeometryReader`, `PreferenceKey` loops | Single-pass constraints layout, frames as data | `FormalSAT`: clamped non-negative sizes, bounded recursion depth; effects: layout cannot write state |
| `@Environment` crashes | Explicit `Env` parameters | Missing value = type error |
| CoreText nondeterminism | Pure-`al` `sfnt` parser + line breaker | `FormalSAT`: every BE read in bounds; malformed font = typed error |
| CA/SwiftUI animation desync | In-process closed-form springs with velocity-preserving retarget | Deterministic, replayable; `f32` math is total (no traps) |
| Leaked GPU / OS handles | `linear struct` `GpuSurface`, `GpuPipeline`, `Framebuffer` + `defer` | `linear` checker rejects leaks & double release on every path |
| Type-checker timeouts | Non-generic streaming builder | Linear-time checking, no overloads |
| No headless tests | Software rasterizer + framebuffer hash, GPU parity test | Tests run inside `al test` |
