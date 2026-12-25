package main

import (
	"encoding/binary"
	"fmt"
	"math/bits"
	"time"
)

const (
	logBytes    = 33554432
	jsonBytes   = 16777216
	tsCount     = 262144
	queryCount  = 2000000
	protoCount  = 500000
	sortCount   = 500000
	matN        = 160
	matReps     = 8
	chachaBytes = 16777216
)

func splitmix64(state *uint64) uint64 {
	*state += 0x9E3779B97F4A7C15
	z := *state
	z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ^ (z >> 27)) * 0x94D049BB133111EB
	return z ^ (z >> 31)
}

func scanLogs(buf []byte, salt uint64) uint64 {
	n := len(buf)
	var lines, err5xx uint64
	acc := salt
	for i := 0; i < n; i++ {
		b := buf[i]
		if b == 10 {
			lines++
			acc += uint64(i)
		} else if b == 53 && i > 0 && i+2 < n && buf[i-1] == 32 {
			d1, d2 := buf[i+1], buf[i+2]
			if d1 >= 48 && d1 <= 57 && d2 >= 48 && d2 <= 57 {
				err5xx++
				acc ^= uint64(i)
			}
		}
	}
	return (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFFFFFF)
}

func scanJson(buf []byte, salt uint64) uint64 {
	inStr, esc := false, false
	var structural, strings uint64
	posHash := salt
	for i, b := range buf {
		if inStr {
			if esc {
				esc = false
			} else if b == 92 {
				esc = true
			} else if b == 34 {
				inStr = false
				strings++
			}
		} else if b == 34 {
			inStr = true
		} else if b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44 {
			structural++
			posHash = posHash*31 + uint64(i) + uint64(b)
		}
	}
	return (structural << 32) ^ (strings << 16) ^ (posHash & 0xFFFFFFFF)
}

func fnv1a64(buf []byte, salt uint64) uint64 {
	h := uint64(0xCBF29CE484222325) ^ salt
	for _, b := range buf {
		h = (h ^ uint64(b)) * 0x00000100000001B3
	}
	return h
}

func queryTimestamps(ts, queries []uint64, salt uint64) uint64 {
	n := len(ts)
	acc := salt
	for _, target := range queries {
		lo, hi := 0, n
		for lo < hi {
			mid := lo + ((hi - lo) >> 1)
			if ts[mid] < target {
				lo = mid + 1
			} else {
				hi = mid
			}
		}
		var v uint64
		if lo < n {
			v = ts[lo]
		}
		acc = acc*131 + uint64(lo) + v
	}
	return acc
}

func putVarint(buf []byte, pos int, v uint64) int {
	for i := 0; i < 10; i++ {
		if v < 0x80 {
			if pos < len(buf) {
				buf[pos] = byte(v)
				pos++
			}
			break
		}
		if pos < len(buf) {
			buf[pos] = byte((v & 0x7F) | 0x80)
			pos++
		}
		v >>= 7
	}
	return pos
}

func readVarint(buf []byte, pos, end int) (int, uint64) {
	var v uint64
	var sh uint
	for i := 0; i < 10 && pos < end; i++ {
		b := buf[pos]
		pos++
		v |= uint64(b&0x7F) << sh
		if (b & 0x80) == 0 {
			break
		}
		sh += 7
	}
	return pos, v
}

func benchProtoWire(wire []byte, count int) uint64 {
	p := 0
	seed := uint64(0x517CC1B727220A95)
	for i := 0; i < count; i++ {
		id := splitmix64(&seed) & 0x0FFFFFFF
		delta := int64(splitmix64(&seed)&0xFFFFFFFF) - 0x7FFFFFFF
		ts := splitmix64(&seed)
		zz := (uint64(delta) << 1) ^ uint64(delta>>63)
		if p < len(wire) {
			wire[p] = 0x08
			p++
		}
		p = putVarint(wire, p, id)
		if p < len(wire) {
			wire[p] = 0x10
			p++
		}
		p = putVarint(wire, p, zz)
		if p+9 <= len(wire) {
			wire[p] = 0x19
			p++
			binary.LittleEndian.PutUint64(wire[p:p+8], ts)
			p += 8
		}
	}
	r := 0
	acc := uint64(p)
	for r < p {
		tag := wire[r]
		r++
		if tag == 0x08 {
			var v uint64
			r, v = readVarint(wire, r, p)
			acc = acc*131 + v
		} else if tag == 0x10 {
			var v uint64
			r, v = readVarint(wire, r, p)
			acc ^= (v >> 1) ^ (0 - (v & 1))
		} else if tag == 0x19 && r+8 <= p {
			acc += binary.LittleEndian.Uint64(wire[r : r+8])
			r += 8
		} else {
			break
		}
	}
	return acc
}

func radixPass(src, dst []uint64, shift uint, counts *[256]uint32) {
	*counts = [256]uint32{}
	for _, v := range src {
		counts[(v>>shift)&0xFF]++
	}
	var sum uint32
	for b := 0; b < 256; b++ {
		c := counts[b]
		counts[b] = sum
		sum += c
	}
	for _, v := range src {
		b := (v >> shift) & 0xFF
		idx := counts[b]
		counts[b] = idx + 1
		dst[idx] = v
	}
}

func benchRadixSort(a, b []uint64) uint64 {
	var counts [256]uint32
	for pass := 0; pass < 4; pass++ {
		sh0 := uint(pass * 16)
		radixPass(a, b, sh0, &counts)
		radixPass(b, a, sh0+8, &counts)
	}
	var acc uint64
	ok := uint64(1)
	for i, v := range a {
		if i > 0 && a[i-1] > v {
			ok = 0
		}
		acc = (acc * 31) ^ v
	}
	return acc ^ ok
}

func benchMatmul(a, b, c []float64, n, reps int) uint64 {
	var acc uint64
	for rep := 0; rep < reps; rep++ {
		clear(c)
		for i := 0; i < n; i++ {
			row := i * n
			for k := 0; k < n; k++ {
				aik := a[row+k]
				boff := k * n
				for j := 0; j < n; j++ {
					c[row+j] += aik * b[boff+j]
				}
			}
		}
		var sum uint64
		for _, v := range c {
			sum += uint64(v)
		}
		acc = acc*131 + sum + uint64(rep)
	}
	return acc
}

func qr(s *[16]uint32, a, b, c, d int) {
	s[a] += s[b]
	s[d] = bits.RotateLeft32(s[d]^s[a], 16)
	s[c] += s[d]
	s[b] = bits.RotateLeft32(s[b]^s[c], 12)
	s[a] += s[b]
	s[d] = bits.RotateLeft32(s[d]^s[a], 8)
	s[c] += s[d]
	s[b] = bits.RotateLeft32(s[b]^s[c], 7)
}

func benchChacha20(buf []byte) uint64 {
	initSt := [16]uint32{0x61707865, 0x3320646E, 0x79622D32, 0x6B206574, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0x09000000, 0x4A000000, 0}
	for i := uint32(0); i < 8; i++ {
		initSt[4+i] = 0x03020100 + i*0x04040404
	}
	blocks := len(buf) / 64
	for blk := 0; blk < blocks; blk++ {
		st := initSt
		st[12] = uint32(blk + 1)
		for r := 0; r < 10; r++ {
			qr(&st, 0, 4, 8, 12)
			qr(&st, 1, 5, 9, 13)
			qr(&st, 2, 6, 10, 14)
			qr(&st, 3, 7, 11, 15)
			qr(&st, 0, 5, 10, 15)
			qr(&st, 1, 6, 11, 12)
			qr(&st, 2, 7, 8, 13)
			qr(&st, 3, 4, 9, 14)
		}
		base := blk * 64
		for w := 0; w < 16; w++ {
			add := initSt[w]
			if w == 12 {
				add = uint32(blk + 1)
			}
			ks := st[w] + add
			off := base + w*4
			v := binary.LittleEndian.Uint32(buf[off:off+4]) ^ ks
			binary.LittleEndian.PutUint32(buf[off:off+4], v)
		}
	}
	h := uint64(0xCBF29CE484222325)
	for i := 0; i < len(buf); i += 64 {
		h = (h ^ uint64(buf[i])) * 0x00000100000001B3
	}
	return h
}

func main() {
	logBuf := make([]byte, logBytes)
	ok := []byte("2026-04-12T10:15:30Z GET /api/v1/orders/98412 200 1421\n")
	errL := []byte("2026-04-12T10:15:31Z POST /api/v1/checkout 503 88420\n")
	for pos, row := 0, uint64(0); pos < logBytes; row++ {
		l := ok
		if (row & 7) == 5 {
			l = errL
		}
		pos += copy(logBuf[pos:], l)
	}
	jsonBuf := make([]byte, jsonBytes)
	rec := []byte(`{"id":48219,"service":"edge-gw","msg":"ok \"quoted\" path","lat_us":312,"tags":["prod","eu"]},`)
	for pos := 0; pos < jsonBytes; {
		pos += copy(jsonBuf[pos:], rec)
	}
	ts := make([]uint64, tsCount)
	seed, cur := uint64(0x243F6A8885A308D3), uint64(1700000000)
	for i := range ts {
		cur += (splitmix64(&seed) & 255) + 1
		ts[i] = cur
	}
	spanTs := cur - 1700000000 + 64
	queries := make([]uint64, queryCount)
	for i := range queries {
		queries[i] = 1700000000 + (splitmix64(&seed) % spanTs)
	}
	wire := make([]byte, 16777216)
	sortA := make([]uint64, sortCount)
	sortB := make([]uint64, sortCount)
	for i := range sortA {
		sortA[i] = splitmix64(&seed)
	}
	matA := make([]float64, matN*matN)
	matB := make([]float64, matN*matN)
	matC := make([]float64, matN*matN)
	for i := 0; i < matN; i++ {
		for j := 0; j < matN; j++ {
			matA[i*matN+j] = float64((i*7 + j*13) & 7)
			matB[i*matN+j] = float64((i*11 + j*5 + 3) & 7)
		}
	}
	ccBuf := make([]byte, chachaBytes)
	for i := range ccBuf {
		ccBuf[i] = byte((i*37 + 11) & 0xFF)
	}
	var total uint64
	run := func(name string, f func() uint64) {
		t0 := time.Now()
		chk := f()
		dt := uint64(time.Since(t0).Nanoseconds())
		total += dt
		fmt.Printf("WORKLOAD=%s NS=%d CHK=%d\n", name, dt, chk)
	}
	run("LOG", func() uint64 { return scanLogs(logBuf, 0) })
	run("JSON", func() uint64 { return scanJson(jsonBuf, 0) })
	run("HASH", func() uint64 { return fnv1a64(logBuf, 0) })
	run("BSEARCH", func() uint64 { return queryTimestamps(ts, queries, 0) })
	run("PROTO", func() uint64 { return benchProtoWire(wire, protoCount) })
	run("SORT", func() uint64 { return benchRadixSort(sortA, sortB) })
	run("MATMUL", func() uint64 { return benchMatmul(matA, matB, matC, matN, matReps) })
	run("CHACHA", func() uint64 { return benchChacha20(ccBuf) })
	fmt.Printf("TOTAL_NS=%d\n", total)
}
