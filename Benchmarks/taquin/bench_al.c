#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

// Compiled directly from Benchmarks/taquin/taquin.al by al (Lane 2 LLVM IR)
extern uint64_t SplitMix64__step(uint64_t state);
extern uint64_t SplitMix64__mix(uint64_t state);
extern uint64_t Taquin__goal_4x4(void);
extern uint64_t Taquin__slide_blank(uint64_t board, size_t blank, size_t next);
extern uint64_t TaquinGenerator__generate_batch(size_t width, uint64_t seed, uint64_t *out, size_t out_len);
extern bool Taquin__verify_solution(uint64_t start, size_t width, const uint8_t *moves, size_t moves_len, size_t move_len);
extern size_t Taquin__step_blank(size_t blank, uint8_t dir, size_t width);
extern uint32_t TaquinSolver__solve(uint64_t board, size_t width, uint8_t *path_out, size_t path_len, uint64_t *stats, size_t stats_len);

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static int cmp_double(const void *a, const void *b) {
    double da = *(const double *)a, db = *(const double *)b;
    return (da > db) - (da < db);
}

static uint64_t scramble_4x4(uint64_t seed, int steps) {
    uint64_t board = Taquin__goal_4x4();
    size_t blank = 15;
    uint8_t last_dir = 4;
    uint64_t st = seed;
    for (int s = 0; s < steps; ++s) {
        size_t nexts[4];
        uint8_t dirs[4];
        int count = 0;
        for (uint8_t d = 0; d < 4; ++d) {
            if (last_dir < 4 && d == (last_dir ^ 1)) continue;
            size_t nxt = Taquin__step_blank(blank, d, 4);
            if (nxt < 16) {
                nexts[count] = nxt;
                dirs[count] = d;
                count++;
            }
        }
        st = SplitMix64__step(st);
        int pick = (int)(SplitMix64__mix(st) % (uint64_t)count);
        board = Taquin__slide_blank(board, blank, nexts[pick]);
        blank = nexts[pick];
        last_dir = dirs[pick];
    }
    return board;
}

int main(void) {
    enum { RUNS = 7, GEN_N = 100000, SOLVE3_N = 2000, SOLVE4_N = 12 };

    uint64_t *boards = (uint64_t *)malloc(GEN_N * sizeof(uint64_t));
    uint64_t solve3[SOLVE3_N];
    uint64_t solve4[SOLVE4_N];
    uint8_t path[128];
    uint64_t stats[2];

    // 1. 3x3 Generation benchmark
    double t_gen3[RUNS];
    uint64_t chk_gen3 = 0;
    for (int r = 0; r < RUNS; ++r) {
        double t0 = now_s();
        chk_gen3 = TaquinGenerator__generate_batch(3, 0x123456789ABCDEF0ULL, boards, GEN_N);
        t_gen3[r] = now_s() - t0;
    }
    qsort(t_gen3, RUNS, sizeof(double), cmp_double);

    // 2. 4x4 Generation benchmark
    double t_gen4[RUNS];
    uint64_t chk_gen4 = 0;
    for (int r = 0; r < RUNS; ++r) {
        double t0 = now_s();
        chk_gen4 = TaquinGenerator__generate_batch(4, 0xFEDCBA9876543210ULL, boards, GEN_N);
        t_gen4[r] = now_s() - t0;
    }
    qsort(t_gen4, RUNS, sizeof(double), cmp_double);

    // Prepare exact shared solve sets
    TaquinGenerator__generate_batch(3, 0xCAFEBABE00000003ULL, solve3, SOLVE3_N);
    for (size_t i = 0; i < SOLVE4_N; ++i) {
        solve4[i] = scramble_4x4(0xDEAD000000000000ULL + (uint64_t)(i + 1) * 7919ULL, 34 + (int)(i % 5) * 2);
    }

    // 3. 3x3 Optimal IDA* Solving benchmark
    double t_s3[RUNS];
    uint64_t moves3_sum = 0, nodes3_sum = 0;
    for (int r = 0; r < RUNS; ++r) {
        moves3_sum = 0;
        nodes3_sum = 0;
        double t0 = now_s();
        for (size_t i = 0; i < SOLVE3_N; ++i) {
            stats[0] = 0;
            stats[1] = 0;
            uint32_t d = TaquinSolver__solve(solve3[i], 3, path, 128, stats, 2);
            moves3_sum += d;
            nodes3_sum += stats[0];
            if (r == 0 && !Taquin__verify_solution(solve3[i], 3, path, 128, d)) {
                fprintf(stderr, "al 3x3 verify FAILED on board %zu\n", i);
                return 2;
            }
        }
        t_s3[r] = now_s() - t0;
    }
    qsort(t_s3, RUNS, sizeof(double), cmp_double);

    // 4. 4x4 (15-puzzle) Hard Optimal IDA* Solving benchmark
    double t_s4[RUNS];
    uint64_t moves4_sum = 0, nodes4_sum = 0;
    for (int r = 0; r < RUNS; ++r) {
        moves4_sum = 0;
        nodes4_sum = 0;
        double t0 = now_s();
        for (size_t i = 0; i < SOLVE4_N; ++i) {
            stats[0] = 0;
            stats[1] = 0;
            uint32_t d = TaquinSolver__solve(solve4[i], 4, path, 128, stats, 2);
            moves4_sum += d;
            nodes4_sum += stats[0];
            if (r == 0 && !Taquin__verify_solution(solve4[i], 4, path, 128, d)) {
                fprintf(stderr, "al 4x4 verify FAILED on board %zu\n", i);
                return 3;
            }
        }
        t_s4[r] = now_s() - t0;
    }
    qsort(t_s4, RUNS, sizeof(double), cmp_double);

    printf("LANG=al\n");
    printf("GEN3_MS=%.3f GEN3_CHK=%016llx\n", t_gen3[RUNS / 2] * 1000.0, (unsigned long long)chk_gen3);
    printf("GEN4_MS=%.3f GEN4_CHK=%016llx\n", t_gen4[RUNS / 2] * 1000.0, (unsigned long long)chk_gen4);
    printf("SOLVE3_MS=%.3f SOLVE3_MOVES=%llu SOLVE3_NODES=%llu\n",
           t_s3[RUNS / 2] * 1000.0, (unsigned long long)moves3_sum, (unsigned long long)nodes3_sum);
    printf("SOLVE4_MS=%.3f SOLVE4_MOVES=%llu SOLVE4_NODES=%llu\n",
           t_s4[RUNS / 2] * 1000.0, (unsigned long long)moves4_sum, (unsigned long long)nodes4_sum);

    free(boards);
    return 0;
}
