# Chart Summary vs. Andersson (1991)

Comparison of the Zig 0.17.0 `-OReleaseFast` median search timings ($N=5{,}000$, $M=100{,}000$, 10 runs across Intel i5-7500T, Apple M1 Pro, AMD Ryzen 7 7700X, and Apple M4 Pro) against Arne Andersson's 1991 paper, *"A Note on Searching in a Binary Search Tree"* ([`searchproc.md`](../searchproc.md)).

## `f32` Keys

### [`f32_facet_grid.png`](f32_facet_grid.png)
![f32 Facet Grid](f32_facet_grid.png)

The 2×2 bars expose a stark tree-shape inversion absent from Andersson's 1991 float results: on Balanced trees, Two-Way and Sentinel both cut latency ~44–56% over Standard/Three-Way across all 4 CPUs (contradicting Andersson's "no sentinel speedup"), whereas on Random trees that lead collapses or reverses (both lose to Standard/Three-Way on Apple M1 Pro and M4 Pro).

### [`f32_heatmap.png`](f32_heatmap.png)
![f32 Heatmap](f32_heatmap.png)

The pale-yellow Balanced pocket (e.g., M4 Pro Two-Way `22.4`/`23.2` ns vs. `56.4`/`56.1` ns Random) refutes Andersson's claim that Two-Way beats balancing—Random Two-Way loses to Balanced Standard on all 4 CPUs for hits and on 3 of 4 for misses (e.g., M1 `71.8` vs. `61.0`/`65.5` ns). Exact cells confirm Andersson's near-parity between Two-Way hits and misses (M1 Balanced `29.2` vs. `29.4` ns; Random `71.8` vs. `71.8` ns).

## 64-Byte String Keys (`SHARED_PREFIX=0`)

### [`string_pre0_facet_grid.png`](string_pre0_facet_grid.png)
![String Prefix 0 Facet Grid](string_pre0_facet_grid.png)

Native Three-Way is the shortest bar in nearly every cluster—realizing the 3-way advantage Andersson noted 1991 languages lacked—while Two-Way loses to Standard on Apple Silicon and only leads on Intel i5-7500T misses. Left vs. right columns show a ~1.5–2× jump on misses across every variant (since miss keys share 63 of 64 bytes with a real key before differing at the last byte).

### [`string_pre0_heatmap.png`](string_pre0_heatmap.png)
![String Prefix 0 Heatmap](string_pre0_heatmap.png)

Alternating light/dark columns quantify that miss penalty even for Two-Way (M1 Balanced `86.6` vs. `154.9` ns; i5-7500T `139.9` vs. `211.5` ns), breaking Andersson's hit/miss parity. Three-Way wins 14 of 16 cells (trailing Two-Way only on i5-7500T misses: `240.5`/`265.9` vs. `211.5`/`232.8` ns), while Two-Way is slowest on Apple Silicon random trees (M4 Random Hits `115.1` ns vs. Standard `61.1` ns and Three-Way `57.6` ns).

## 64-Byte String Keys (`SHARED_PREFIX=48`)

### [`string_pre48_facet_grid.png`](string_pre48_facet_grid.png)
![String Prefix 48 Facet Grid](string_pre48_facet_grid.png)

With 48 shared prefix bytes, Standard's bars tower over every other variant across all CPUs—vindicating Andersson's premise once comparisons actually dominate. Unlike 1991, native Three-Way and SIMD-backed Sentinel match or beat Two-Way on M1 Pro, Ryzen 7700X, and M4 Pro, leaving Intel i5-7500T as the lone CPU where Two-Way clearly wins.

### [`string_pre48_heatmap.png`](string_pre48_heatmap.png)
![String Prefix 48 Heatmap](string_pre48_heatmap.png)

Andersson's "beats balancing" claim returns for Two-Way on i5-7500T (Random Two-Way `705.6`/`779.3` ns vs. Balanced Standard `924.3`/`1162.6` ns, -41% to -49%) and on misses across all 4 CPUs; on M1 Pro, Ryzen 7700X, and M4 Pro, Three-Way sweeps all 12 cells and beats Balanced Standard across both hits and misses (M4 Random Three-Way `312.7`/`371.9` ns vs. Balanced Standard `363.6`/`454.1` ns). SIMD-backed Sentinel also overturns Andersson's dismissal of sentinels, running 25–42% faster than Standard in every cell.
