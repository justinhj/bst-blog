const std = @import("std");
const zm = @import("zmida");
const bts_std = @import("binary_tree_std.zig");
const bts_sentinel = @import("binary_tree_sentinel.zig");
const main_bench = @import("main.zig");

pub const __zm__callmod__ = std.builtin.CallModifier.never_inline;

const IntTreeStd = bts_std.BinaryTreeStd(f32);
const IntTreeSentinel = bts_sentinel.BinaryTreeSentinel(f32);

const DEFAULT_NUM_ELEMENTS: usize = 5_000;
const DEFAULT_NUM_ITERATIONS: usize = 100_000;

// Global state — swapped between studies
var g_tree_std: IntTreeStd.Tree = null;
var g_tree_sentinel: IntTreeSentinel = undefined;
var g_search_keys: []f32 = undefined;
var g_key_count: usize = 0;

// ---- bench functions (read from globals) ----

export fn bench_member(_: [*c]f32, _: usize) u64 {
    const keys = g_search_keys[0..g_key_count];
    var hash: u32 = 0;
    for (keys) |key| {
        const found = IntTreeStd.member(key, g_tree_std);
        const res: u32 = if (found) @bitCast(key) else 0;
        hash = hash *% 33 +% res;
    }
    return hash;
}

export fn bench_sentinel(_: [*c]f32, _: usize) u64 {
    const keys = g_search_keys[0..g_key_count];
    var hash: u32 = 0;
    for (keys) |key| {
        const found = g_tree_sentinel.member(key);
        const res: u32 = if (found) @bitCast(key) else 0;
        hash = hash *% 33 +% res;
    }
    return hash;
}

export fn bench_member2(_: [*c]f32, _: usize) u64 {
    const keys = g_search_keys[0..g_key_count];
    var hash: u32 = 0;
    for (keys) |key| {
        const found = IntTreeStd.member2(key, g_tree_std);
        const res: u32 = if (found) @bitCast(key) else 0;
        hash = hash *% 33 +% res;
    }
    return hash;
}

export fn bench_member3(_: [*c]f32, _: usize) u64 {
    const keys = g_search_keys[0..g_key_count];
    var hash: u32 = 0;
    for (keys) |key| {
        const found = IntTreeStd.member3(key, g_tree_std);
        const res: u32 = if (found) @bitCast(key) else 0;
        hash = hash *% 33 +% res;
    }
    return hash;
}

// ---- tree building helpers ----

fn insertBalancedStd(
    allocator: std.mem.Allocator,
    keys: []const f32,
    tree: IntTreeStd.Tree,
) !IntTreeStd.Tree {
    if (keys.len == 0) return tree;
    const mid = keys.len / 2;
    var new_tree = try IntTreeStd.insert(allocator, keys[mid], tree);
    new_tree = try insertBalancedStd(allocator, keys[0..mid], new_tree);
    new_tree = try insertBalancedStd(allocator, keys[mid + 1 ..], new_tree);
    return new_tree;
}

fn insertBalancedSentinel(
    allocator: std.mem.Allocator,
    keys: []const f32,
    tree: *IntTreeSentinel,
) !void {
    if (keys.len == 0) return;
    const mid = keys.len / 2;
    try tree.insert(allocator, keys[mid]);
    try insertBalancedSentinel(allocator, keys[0..mid], tree);
    try insertBalancedSentinel(allocator, keys[mid + 1 ..], tree);
}

fn buildBothRandom(allocator: std.mem.Allocator, keys: []const f32) !void {
    g_tree_std = null;
    for (keys) |key| g_tree_std = try IntTreeStd.insert(allocator, key, g_tree_std);

    g_tree_sentinel = try IntTreeSentinel.init(allocator);
    for (keys) |key| try g_tree_sentinel.insert(allocator, key);
}

fn buildBothBalanced(allocator: std.mem.Allocator, keys: []const f32) !void {
    const sorted = try allocator.alloc(f32, keys.len);
    defer allocator.free(sorted);
    @memcpy(sorted, keys);
    std.mem.sort(f32, sorted, {}, std.sort.asc(f32));

    g_tree_std = null;
    g_tree_std = try insertBalancedStd(allocator, sorted, g_tree_std);

    g_tree_sentinel = try IntTreeSentinel.init(allocator);
    try insertBalancedSentinel(allocator, sorted, &g_tree_sentinel);
}

fn parseEnvUsize(environ_map: anytype, name: []const u8, default_value: usize) usize {
    if (environ_map.get(name)) |val| {
        return std.fmt.parseInt(usize, val, 10) catch |err| {
            std.debug.print("Error: Failed to parse {s}='{s}': {}\n", .{ name, val, err });
            std.process.exit(1);
        };
    }
    return default_value;
}

fn verifyAgreement(label: []const u8) !void {
    const h_std = bench_member(null, 0);
    const h_sen = bench_sentinel(null, 0);
    const h_two = bench_member2(null, 0);
    const h_thr = bench_member3(null, 0);
    if (h_std != h_sen or h_std != h_two or h_std != h_thr) {
        std.debug.print(
            "Error: Hash mismatch in '{s}': std=0x{x} sentinel=0x{x} two=0x{x} three=0x{x}\n",
            .{ label, h_std, h_sen, h_two, h_thr },
        );
        return error.VariantMismatch;
    }
}

fn resolveGitSha(allocator: std.mem.Allocator, io: std.Io) []const u8 {
    const rev = std.process.run(allocator, io, .{
        .argv = &.{ "git", "rev-parse", "--short", "HEAD" },
    }) catch return "unknown";
    if (!rev.term.success()) return "unknown";
    const sha = std.mem.trim(u8, rev.stdout, " \t\r\n");
    if (sha.len == 0) return "unknown";

    const st = std.process.run(allocator, io, .{
        .argv = &.{ "git", "status", "--porcelain", "--untracked-files=no" },
    }) catch return sha;
    if (!st.term.success()) return sha;
    const status = std.mem.trim(u8, st.stdout, " \t\r\n");
    if (status.len > 0) {
        return std.fmt.allocPrint(allocator, "{s}-dirty", .{sha}) catch sha;
    }
    return sha;
}

// ---- run one study ----

/// `out_prefix` should omit the `.txt` extension because `zmida.Study.write_text`
/// appends `.txt` automatically via `get_file()`. Appends the git commit hash
/// so runs at different commits do not overwrite each other.
fn runStudy(label: []const u8, out_prefix: []const u8, git_sha: []const u8) !void {
    try verifyAgreement(label);

    const funcs = .{ bench_member, bench_sentinel, bench_member2, bench_member3 };
    const args: struct { [*c]f32, usize } = .{ @ptrCast(g_search_keys), g_key_count };

    const config: zm.Config = .byadapt(.{});

    var study = try zm.Study.run(label, config, funcs, args);
    defer study.deinit();

    var out_buf: [256]u8 = undefined;
    const out_base = try std.fmt.bufPrint(&out_buf, "{s}-{s}", .{ out_prefix, git_sha });
    try study.write_text(out_base, .{ .mode = .thru });
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const git_sha = resolveGitSha(allocator, init.io);

    zm.init(&init, .{ .pin_cpu = 1, .perf_cpu = true, .set_prio = -10 });

    const num_elements = parseEnvUsize(init.environ_map, "NUM_ELEMENTS", DEFAULT_NUM_ELEMENTS);
    const num_iterations = parseEnvUsize(init.environ_map, "NUM_ITERATIONS", DEFAULT_NUM_ITERATIONS);
    if (num_elements == 0 or num_iterations == 0) {
        std.debug.print("Error: NUM_ELEMENTS and NUM_ITERATIONS must be > 0\n", .{});
        std.process.exit(1);
    }

    // Match main.zig: hardcoded seed + deduplicated f32 keys so the tree has
    // exactly `num_elements` distinct nodes.
    var prng = std.Random.DefaultPrng.init(0x1287ab29);
    const random = prng.random();

    const tree_keys = try allocator.alloc(f32, num_elements);
    var seen = std.AutoHashMap(u32, void).init(allocator);
    defer seen.deinit();
    try seen.ensureTotalCapacity(@intCast(num_elements));
    var key_idx: usize = 0;
    while (key_idx < num_elements) {
        const val = random.float(f32);
        const bits: u32 = @bitCast(val);
        const gop = seen.getOrPutAssumeCapacity(bits);
        if (!gop.found_existing) {
            tree_keys[key_idx] = val;
            key_idx += 1;
        }
    }

    // Match Andersson's 1991 experiment via main.zig's generateSearchKeys:
    //   - Hits: each distinct key searched exactly M/N times, shuffled
    //   - Misses: exact f64 midpoints between adjacent sorted keys plus
    //     nextAfter(max, +inf), each searched exactly M/N times, shuffled
    // Snapshot PRNG state so both hit and miss shuffles match standalone main.zig runs.
    var hit_prng = prng;
    var miss_prng = prng;
    const hit_keys = try main_bench.generateSearchKeys(allocator, hit_prng.random(), num_iterations, num_elements, tree_keys, 100);
    const miss_keys = try main_bench.generateSearchKeys(allocator, miss_prng.random(), num_iterations, num_elements, tree_keys, 0);

    // ---- 1 & 2. Random tree (hits & misses) ----
    try buildBothRandom(allocator, tree_keys);

    g_search_keys = hit_keys;
    g_key_count = num_iterations;
    try runStudy("random-hit", "bst-search-random-hit", git_sha);

    g_search_keys = miss_keys;
    g_key_count = num_iterations;
    try runStudy("random-miss", "bst-search-random-miss", git_sha);

    // ---- 3 & 4. Balanced tree (hits & misses) ----
    try buildBothBalanced(allocator, tree_keys);

    g_search_keys = hit_keys;
    g_key_count = num_iterations;
    try runStudy("balanced-hit", "bst-search-balanced-hit", git_sha);

    g_search_keys = miss_keys;
    g_key_count = num_iterations;
    try runStudy("balanced-miss", "bst-search-balanced-miss", git_sha);
}