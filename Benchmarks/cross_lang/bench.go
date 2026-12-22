package main

import (
	"fmt"
	"sort"
	"time"
)

const (
	logBytes   = 33554432
	jsonBytes  = 16777216
	tsCount    = 262144
	queryCount = 2000000
)

func splitmix64(state *uint64) uint64 {
	*state += 0x9E3779B97F4A7C15
	z := *state
	z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ^ (z >> 27)) * 0x94D049BB133111EB
	return z ^ (z >> 31)
}

//go:noinline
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

//go:noinline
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

//go:noinline
func fnv1a64(buf []byte, salt uint64) uint64 {
	h := uint64(0xCBF29CE484222325) ^ salt
	for _, b := range buf {
		h = (h ^ uint64(b)) * 0x00000100000001B3
	}
	return h
}

//go:noinline
func queryTimestamps(ts []uint64, queries []uint64, salt uint64) uint64 {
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
		idx := lo
		if idx >= n {
			idx = n - 1
		}
		acc = (acc * 1315423911) ^ (ts[idx] - target)
	}
	return acc
}

func runBench(prefix string, fn func(uint64) uint64) {
	chk := fn(99)
	samples := make([]int64, 7)
	for r := 0; r < 7; r++ {
		t0 := time.Now()
		chk ^= fn(uint64(r))
		samples[r] = time.Since(t0).Nanoseconds()
	}
	sort.Slice(samples, func(i, j int) bool { return samples[i] < samples[j] })
	fmt.Printf("%s_NS=%d %s_CHK=%d\n", prefix, samples[3], prefix, chk)
}

func main() {
	logTmpl := []byte("GET /api/v1/items/000000000000 HTTP/1.1 200 0000000000000001420\n")
	logBuf := make([]byte, logBytes)
	for r := 0; r < (logBytes >> 6); r++ {
		base := r << 6
		copy(logBuf[base:base+64], logTmpl)
		if r%17 == 0 {
			logBuf[base+40] = '5'
			logBuf[base+41] = '0'
			logBuf[base+42] = '3'
		}
		logBuf[base+29] = byte('0' + (r & 7))
	}

	jsonTmpl := []byte("{\"id\":100001,\"ok\":true,\"msg\":\"hi \\\"ok\\\"!\",\"n\":[1,2,3,4,5,6,7]},\n")
	jsonBuf := make([]byte, jsonBytes)
	for r := 0; r < (jsonBytes >> 6); r++ {
		base := r << 6
		copy(jsonBuf[base:base+64], jsonTmpl)
		jsonBuf[base+11] = byte('0' + (r & 7))
	}

	ts := make([]uint64, tsCount)
	queries := make([]uint64, queryCount)
	var st uint64 = 0x123456789ABCDEF0
	ts[0] = 1700000000000
	for i := 1; i < tsCount; i++ {
		ts[i] = ts[i-1] + 10 + (splitmix64(&st) & 127)
	}
	minT := ts[0]
	span := (ts[tsCount-1] - minT) + 1
	for q := 0; q < queryCount; q++ {
		queries[q] = minT + (splitmix64(&st) % span)
	}

	runBench("LOG", func(s uint64) uint64 { return scanLogs(logBuf, s) })
	runBench("JSON", func(s uint64) uint64 { return scanJson(jsonBuf, s) })
	runBench("HASH", func(s uint64) uint64 { return fnv1a64(logBuf, s) })
	runBench("TS", func(s uint64) uint64 { return queryTimestamps(ts, queries, s) })
}
