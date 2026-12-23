/// Flat-tape zero-object XML 1.0 & HTML5-subset tokenizer and DOM document (`al.std.text.markup.document`) —
/// ported and improved from `AemiHTML` (`HTMLTokens` flat tape) + `AemiXML` (`XMLReader` / `XMLTree`).
///
/// Security invariants (inherited from `AemiXML` & `AemiHTML`):
/// - **XXE-proof by construction:** `<!DOCTYPE>` is refused by default (or skipped without reading
///   internal subset declarations in `skipDoctype` / HTML mode — zero external entities ever expanded).
/// - **XML 1.0 §2.2 validated:** rejects illegal C0 controls, overlong UTF-8, surrogates, `U+FFFE/U+FFFF`.
/// - **Zero per-node heap objects:** entire document lives in 1 flat 64-bit token tape + 1 scratch
///   byte arena (only populated when `&entity;` or `\r\n` normalization actually modifies bytes).
/// - **Bounded depth & attribute limits** (`maxDepth <= 256`, `maxAttrs <= 256`), duplicate attribute
///   rejection, and strict end-tag matching in XML mode.
///
/// ```al
/// let strict: MarkupOptions = MarkupOptions.xmlStrict()
/// let html: MarkupOptions = MarkupOptions.html()
/// expect(strict.strictXML && !html.strictXML)
/// ```
proven mod al.std.text.markup.document

use al.std.text.markup.tape

/// Parser mode and security limits matching `AemiXML.XMLReader.Options` + HTML5 void-element support.
pub struct MarkupOptions: Sendable {
    /// Strict XML 1.0 mode (`true`) vs forgiving HTML/SVG fragment mode (`false`).
    pub let strictXML: bool
    /// Skip `<!DOCTYPE ...>` without reading declarations (`false` refuses DTD in XML mode).
    pub let skipDoctype: bool
    /// Maximum element nesting depth (`1..256`).
    pub let maxDepth: u32
    /// Maximum attributes per start element (`1..256`).
    pub let maxAttributes: u32

    invariant { self.maxDepth >= 1 && self.maxDepth <= 256 && self.maxAttributes >= 1 && self.maxAttributes <= 256 }

    /// Strict XML 1.0 preset (`static var` enabling `let o: MarkupOptions = .strict`).
    pub static var strict: MarkupOptions { MarkupOptions.xmlStrict() }

    /// Strict W3C XML 1.0 security-first defaults (refuses DTD, validates UTF-8 + XML 1.0 §2.2).
    pub static fun xmlStrict() -> MarkupOptions {
        MarkupOptions(strictXML: true, skipDoctype: false, maxDepth: 256, maxAttributes: 256)
    }

    /// XML 1.0 mode suitable for SVG files (allows skipping `<!DOCTYPE svg ...>` without expanding entities).
    pub static fun svg() -> MarkupOptions {
        MarkupOptions(strictXML: true, skipDoctype: true, maxDepth: 128, maxAttributes: 128)
    }

    /// Forgiving HTML5-subset mode (void tags `br/hr/img/meta/link/input`, unquoted attrs).
    pub static fun html() -> MarkupOptions {
        MarkupOptions(strictXML: false, skipDoctype: true, maxDepth: 256, maxAttributes: 256)
    }
}

/// Linear flat-tape parsed XML / HTML / SVG document (`0` per-element heap allocations).
///
/// Tape slot stream format (ported from `AemiHTML.HTMLTokens`):
/// - `startElement`: `aux = attrCount | (selfClosing << 12)`, `low = nextTokenIndex`;
///   followed by `slot+1 = name`, then `attrCount` pairs of `(name, value)`.
/// - `endElement`: `low = nextTokenIndex`; followed by `slot+1 = name`.
/// - `text` / `cdata` / `comment`: range slot (`nextTokenIndex = slot + 1`).
/// - `processingInstruction`: `low = nextTokenIndex`; followed by `slot+1 = target`, `slot+2 = data`.
pub linear struct MarkupDocument {
    let source: u64
    let sourceLen: u64
    let ownsSource: bool
    let tape: u64
    let tapeCap: u64
    let scratch: u64
    let scratchCap: u64
    let meta: u64

    private static fun freePartial(_ meta: u64, _ tape: u64, _ scratch: u64) spec { effects unsafe } {
        if meta != 0 {
            UnsafeRawBuffer.free(meta)
        }
        if tape != 0 {
            UnsafeRawBuffer.free(tape)
        }
        if scratch != 0 {
            UnsafeRawBuffer.free(scratch)
        }
    }

    /// Allocates an empty `MarkupDocument` viewing `source[0..sourceLen]` with flat tape & scratch capacities.
    /// Passing `0` auto-sizes proportionally to `sourceLen` (bounded to `4M` slots / `16 MiB` scratch).
    pub static fun create(
        source: u64, sourceLen: u64, ownsSource: bool, tapeCap: u32 = 0, scratchCap: u32 = 0
    ) -> MarkupDocument
    spec { effects unsafe } {
        let autoTape: u64 = (sourceLen >> 1) +% 512
        let reqTape: u64 = tapeCap == 0 ? autoTape : (tapeCap as u64)
        let tc: u64 = reqTape < 64 ? 64 : (reqTape > 4_194_304 ? 4_194_304 : reqTape)
        let autoScratch: u64 = sourceLen +% 512
        let reqScratch: u64 = scratchCap == 0 ? autoScratch : (scratchCap as u64)
        let sc: u64 = reqScratch < 256 ? 256 : (reqScratch > 16_777_216 ? 16_777_216 : reqScratch)
        let meta: u64 = UnsafeRawBuffer.alloc(bytes: 32)
        let tape: u64 = UnsafeRawBuffer.alloc(bytes: tc *% 8)
        let scratch: u64 = UnsafeRawBuffer.alloc(bytes: sc)
        if meta == 0 || tape == 0 || scratch == 0 {
            MarkupDocument.freePartial(meta, tape, scratch)
            return MarkupDocument(
                source: source, sourceLen: sourceLen, ownsSource: ownsSource,
                tape: 0, tapeCap: 0, scratch: 0, scratchCap: 0, meta: 0
            )
        }
        var mp: *u64 = meta
        mp[0] = 0
        mp[1] = 0
        MarkupDocument(
            source: source, sourceLen: sourceLen, ownsSource: ownsSource,
            tape: tape, tapeCap: tc,
            scratch: scratch, scratchCap: sc,
            meta: meta
        )
    }

    /// Deterministically frees tape, scratch, and owned source copy (auto-synthesized on scope exit).
    pub consuming fun release() {
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.free(self.meta) }
        }
        if self.scratch != 0 {
            unsafe { UnsafeRawBuffer.free(self.scratch) }
        }
        if self.tape != 0 {
            unsafe { UnsafeRawBuffer.free(self.tape) }
        }
        if self.ownsSource && self.source != 0 {
            unsafe { UnsafeRawBuffer.free(self.source) }
        }
    }

    /// Returns `true` when tape, scratch, and metadata allocations succeeded.
    pub fun isValid() -> bool { self.tape != 0 && self.scratch != 0 && self.meta != 0 }

    /// Number of 64-bit slots recorded on the tape.
    pub fun slotCount() -> u32 {
        self.meta == 0 ? 0 : (unsafe { (self.meta as *u64)[0] } as u32)
    }
    /// Total byte length of the backing source buffer.
    pub fun sourceLength() -> u64 { self.sourceLen }
    /// Number of decoded bytes written into `scratch`.
    pub fun scratchCount() -> u32 {
        self.meta == 0 ? 0 : (unsafe { (self.meta as *u64)[1] } as u32)
    }
    /// Raw source buffer address (`effects unsafe`).
    pub fun rawSource() -> u64 spec { effects unsafe } { self.source }
    /// Raw scratch buffer address (`effects unsafe`).
    pub fun rawScratch() -> u64 spec { effects unsafe } { self.scratch }
    /// Scratch buffer capacity in bytes.
    pub fun scratchCapacity() -> u64 { self.scratchCap }

    /// Appends one 64-bit `slot` to the tape and returns its slot index.
    pub fun pushSlot(_ slot: u64) throws(MarkupError) -> u32
    spec { effects unsafe } {
        if self.tape == 0 || self.meta == 0 {
            throw .capacityExceeded(0)
        }
        var mp: *u64 = self.meta
        var tp: *u64 = self.tape
        let n: u64 = mp[0]
        if n >= self.tapeCap {
            throw .capacityExceeded(n as u32)
        }
        tp[n] = slot
        mp[0] = n +% 1
        n as u32
    }

    /// Overwrites an existing tape slot (used to backpatch `nextTokenIndex` and `attrCount`).
    pub fun setSlot(at idx: u32, _ slot: u64)
    spec { effects unsafe } {
        if self.tape != 0 && (idx as u64) < self.tapeCap {
            var tp: *u64 = self.tape
            tp[idx as u64] = slot
        }
    }

    /// Reads 64-bit tape slot `idx` (`0` if out of bounds).
    pub fun slot(_ idx: u32) -> u64 {
        if self.tape == 0 || (idx as u64) >= (self.slotCount() as u64) {
            return 0
        }
        unsafe { (self.tape as *u64)[idx as u64] }
    }

    /// Updates scratch write cursor after decoding entities or normalizing line breaks.
    pub fun setScratchCount(_ newLen: u64)
    spec { effects unsafe } {
        if self.meta != 0 && newLen <= self.scratchCap {
            var mp: *u64 = self.meta
            mp[1] = newLen
        }
    }

    /// Returns the next token slot index following token `idx`.
    pub fun nextToken(_ idx: u32) -> u32 {
        let s: u64 = self.slot(idx)
        let t: u8 = TapeSlot.tag(s)
        if t == MarkupTag.startElement() || t == MarkupTag.endElement()
            || t == MarkupTag.processingInstruction() {
            return TapeSlot.low(s)
        }
        idx +% 1
    }

    /// Resolves the backing byte pointer (`source` or `scratch`) for range-shaped `slot` (`effects unsafe`).
    pub fun rangeBuffer(_ rangeSlot: u64) -> u64 spec { effects unsafe } {
        TapeSlot.inScratch(rangeSlot) ? self.scratch : self.source
    }

    /// Returns the bounds-checked valid byte length of `rangeSlot` (`0` if out of range).
    pub fun rangeSafeLength(_ rangeSlot: u64) -> u32 {
        let inSc: bool = TapeSlot.inScratch(rangeSlot)
        let buf: u64 = inSc ? self.scratch : self.source
        let cap: u64 = inSc ? self.scratchCap : self.sourceLen
        let off = TapeSlot.low(rangeSlot) as u64
        let len = TapeSlot.rangeLength(rangeSlot) as u64
        if buf == 0 || off > cap || len > cap -% off {
            return 0
        }
        len as u32
    }

    /// Reads one byte at `index` within `rangeSlot` (bounds-checked; returns `0` if out of range).
    pub fun rangeByte(_ rangeSlot: u64, at index: u32) -> u8 {
        let safeLen: u32 = self.rangeSafeLength(rangeSlot)
        if index >= safeLen {
            return 0
        }
        let buf: *u8 = TapeSlot.inScratch(rangeSlot) ? self.scratch : self.source
        let off = TapeSlot.low(rangeSlot) as u64
        unsafe { buf[off +% (index as u64)] }
    }

    /// Returns `true` when `rangeSlot` begins with lowercase ASCII `prefix` (case-insensitive, bounds-checked).
    pub fun rangeHasPrefixLower(_ rangeSlot: u64, _ prefix: Str) -> bool {
        let safeLen: u32 = self.rangeSafeLength(rangeSlot)
        let buf: *u8 = TapeSlot.inScratch(rangeSlot) ? self.scratch : self.source
        let pp = prefix as *u8
        let off = TapeSlot.low(rangeSlot) as u64
        for i in 0..64 {
            let pb: u8 = unsafe { pp[i] }
            if pb == 0 {
                return true
            }
            if (i as u32) >= safeLen {
                return false
            }
            let rb: u8 = unsafe { buf[off +% (i as u64)] }
            let low: u8 = (rb >= 'A' && rb <= 'Z') ? (rb + 32) : rb
            if low != pb {
                return false
            }
        }
        false
    }

    /// Compares a range-shaped `slot` against static string `lit` (case-sensitive, bounds-checked).
    pub fun rangeEquals(_ rangeSlot: u64, _ lit: Str) -> bool {
        let inSc: bool = TapeSlot.inScratch(rangeSlot)
        let buf: u64 = inSc ? self.scratch : self.source
        let cap: u64 = inSc ? self.scratchCap : self.sourceLen
        let off = TapeSlot.low(rangeSlot) as u64
        let len = TapeSlot.rangeLength(rangeSlot) as u64
        if buf == 0 || off > cap || len > cap -% off {
            return false
        }
        unsafe { MarkupCodec.eqBytes(buf, start: off, end: off +% len, lit) }
    }

    /// Compares a range-shaped `slot` against lowercase `lit` (ASCII case-insensitive, bounds-checked).
    pub fun rangeEqualsLower(_ rangeSlot: u64, _ lit: Str) -> bool {
        let inSc: bool = TapeSlot.inScratch(rangeSlot)
        let buf: u64 = inSc ? self.scratch : self.source
        let cap: u64 = inSc ? self.scratchCap : self.sourceLen
        let off = TapeSlot.low(rangeSlot) as u64
        let len = TapeSlot.rangeLength(rangeSlot) as u64
        if buf == 0 || off > cap || len > cap -% off {
            return false
        }
        unsafe { MarkupCodec.eqLowerASCII(buf, start: off, end: off +% len, lit) }
    }

    /// Returns the number of attributes on a `startElement` token at `idx`.
    pub fun attributeCount(_ idx: u32) -> u32 {
        let s: u64 = self.slot(idx)
        TapeSlot.tag(s) == MarkupTag.startElement() ? (TapeSlot.aux(s) & 0x0FFF) : 0
    }

    /// Returns `true` when the `startElement` token at `idx` was self-closing (`<tag/>`).
    pub fun isSelfClosing(_ idx: u32) -> bool {
        let s: u64 = self.slot(idx)
        TapeSlot.tag(s) == MarkupTag.startElement() && (TapeSlot.aux(s) & 0x1000) != 0
    }

    /// Returns the name slot of a `startElement` or `endElement` token at `idx`.
    pub fun elementNameSlot(_ idx: u32) -> u64 { self.slot(idx +% 1) }

    /// Finds the decoded value slot for attribute `name` on `startElement` at `idx` (`0` if absent).
    pub fun findAttributeValue(tokenIdx: u32, _ name: Str, caseInsensitive: bool = false) -> u64 {
        let cnt = self.attributeCount(tokenIdx) as usize
        for a in 0..cnt {
            let nSlot: u64 = self.slot(tokenIdx +% 2 +% ((a as u32) *% 2))
            let matched: bool = caseInsensitive
            ? self.rangeEqualsLower(nSlot, name)
            : self.rangeEquals(nSlot, name)
            if matched {
                return self.slot(tokenIdx +% 3 +% ((a as u32) *% 2))
            }
        }
        0
    }
}

suite "MarkupDocument Linear Tape & Bounds-Checked Attribute Queries" {
    test "pushes startElement + attribute slots and resolves attribute values case-sensitively and insensitively" {
        let raw: Span<u8> = "divIdVal"
        let doc: MarkupDocument = unsafe {
            MarkupDocument.create(source: raw.rawPtr as u64, sourceLen: raw.count as u64, ownsSource: false)
        }
        var ok = true
        do {
            let startSlot: u64 = TapeSlot.packRange(tag: MarkupTag.startElement(), offset: 0, length: 0, inScratch: false) | ((1 as u64) << 32)
            let nameSlot: u64 = TapeSlot.packRange(tag: MarkupTag.name(), offset: 0, length: 3, inScratch: false)
            let attrKey: u64 = TapeSlot.packRange(tag: MarkupTag.name(), offset: 3, length: 2, inScratch: false)
            let attrVal: u64 = TapeSlot.packRange(tag: MarkupTag.value(), offset: 5, length: 3, inScratch: false)
            let _i0: u32 = try doc.pushSlot(startSlot)
            let _i1: u32 = try doc.pushSlot(nameSlot)
            let _i2: u32 = try doc.pushSlot(attrKey)
            let _i3: u32 = try doc.pushSlot(attrVal)
            expect(doc.isValid() && doc.slotCount() == 4)
            expect(doc.rangeEquals(doc.elementNameSlot(0), "div"))
            expect(doc.rangeEquals(doc.findAttributeValue(tokenIdx: 0, "Id", caseInsensitive: false), "Val"))
            expect(doc.rangeEquals(doc.findAttributeValue(tokenIdx: 0, "id", caseInsensitive: true), "Val"))
        } catch _ {
            ok = false
        }
        expect(ok)
    }
}
