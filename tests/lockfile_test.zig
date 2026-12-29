//! Lockfile Parser Tests

const std = @import("std");
const yarn_v1 = @import("../src/lockfile/yarn_v1.zig");
const nayr_fmt = @import("../src/lockfile/nayr_format.zig");
const lockfile_types = @import("../src/lockfile/types.zig");

test "yarn v1 parse: simple entry" {
    const allocator = std.testing.allocator;

    const src =
        \\# yarn lockfile v1
        \\
        \\"lodash@^4.17.0":
        \\  version "4.17.21"
        \\  resolved "https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz#abc123"
        \\  integrity sha512-deadbeef
        \\
    ;

    var lock = try yarn_v1.parseSlice(allocator, src);
    defer lock.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 1), lock.entries.len);
    const entry = lock.entries[0];
    try std.testing.expectEqualStrings("4.17.21", entry.version);
    // Hash fragment should be stripped from resolved URL.
    try std.testing.expectEqualStrings(
        "https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz",
        entry.resolved,
    );
    try std.testing.expectEqualStrings("sha512-deadbeef", entry.integrity);
}

test "yarn v1 parse: multi-pattern entry" {
    const allocator = std.testing.allocator;

    const src =
        \\# yarn lockfile v1
        \\
        \\"lodash@^4.17.0", "lodash@^4.17.21":
        \\  version "4.17.21"
        \\  resolved "https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz"
        \\  integrity sha512-deadbeef
        \\
    ;

    var lock = try yarn_v1.parseSlice(allocator, src);
    defer lock.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 1), lock.entries.len);
    try std.testing.expectEqual(@as(usize, 2), lock.entries[0].patterns.len);
}

test "nayr format: round-trip" {
    const allocator = std.testing.allocator;

    const src =
        \\# nayr lockfile v1
        \\
        \\lodash@^4.17.0, lodash@^4.17.21:
        \\  version: 4.17.21
        \\  resolved: https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz
        \\  integrity: sha512-deadbeef
        \\
    ;

    var lock = try nayr_fmt.parseSlice(allocator, src);
    defer lock.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 1), lock.entries.len);
    const e = lock.entries[0];
    try std.testing.expectEqualStrings("4.17.21", e.version);
    try std.testing.expectEqualStrings(
        "https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz",
        e.resolved,
    );
}

test "nayr format: git and URL patterns keep everything after the scheme" {
    const allocator = std.testing.allocator;

    // Headers written by nayr itself: the second pattern carries "https:" inside it
    const src =
        \\# nayr lockfile v1
        \\
        \\@lemon/debug@https://github.com/even7hq/lemon-debug.git#44875e74de1ca1c20da24257e9762942c2871845, @lemon/debug@git+https://github.com/even7hq/lemon-debug.git:
        \\  version: https://github.com/even7hq/lemon-debug.git#44875e74de1ca1c20da24257e9762942c2871845
        \\  resolved: git+https://github.com/even7hq/lemon-debug.git
        \\
        \\lodash@^4.17.21:
        \\  version: 4.17.21
        \\  resolved: https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz
        \\
    ;

    var lock = try nayr_fmt.parseSlice(allocator, src);
    defer lock.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 2), lock.entries.len);
    try std.testing.expectEqual(@as(usize, 2), lock.entries[0].patterns.len);
    try std.testing.expectEqualStrings(
        "@lemon/debug@git+https://github.com/even7hq/lemon-debug.git",
        lock.entries[0].patterns[1],
    );

    // The lookup the frozen-lockfile check and the resolver do for a git dependency
    const entry = lock.get("@lemon/debug@git+https://github.com/even7hq/lemon-debug.git");
    try std.testing.expect(entry != null);
    try std.testing.expectEqualStrings("git+https://github.com/even7hq/lemon-debug.git", entry.?.resolved);
    try std.testing.expect(lock.get("lodash@^4.17.21") != null);

    // The truncated pattern older parsers produced is not a key
    try std.testing.expect(lock.get("@lemon/debug@https") == null);
}

test "nayr format: git patterns survive a write and parse round-trip" {
    const allocator = std.testing.allocator;

    const src =
        \\# nayr lockfile v1
        \\
        \\@lemon/debug@git+https://github.com/even7hq/lemon-debug.git:
        \\  version: https://github.com/even7hq/lemon-debug.git#44875e74de1ca1c20da24257e9762942c2871845
        \\  resolved: git+https://github.com/even7hq/lemon-debug.git
        \\
    ;

    var lock = try nayr_fmt.parseSlice(allocator, src);
    defer lock.deinit(allocator);

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realpathAlloc(allocator, ".");
    defer allocator.free(dir);
    const path = try std.fs.path.join(allocator, &.{ dir, "nayr.lock" });
    defer allocator.free(path);

    try nayr_fmt.writeFile(&lock, path, allocator);

    var again = try nayr_fmt.parseFile(allocator, path);
    defer again.deinit(allocator);

    try std.testing.expect(again.get("@lemon/debug@git+https://github.com/even7hq/lemon-debug.git") != null);
}

test "local filesystem path detection" {
    try std.testing.expect(lockfile_types.isLocalFilesystemPath("/home/dev/workspace/pkg"));
    try std.testing.expect(lockfile_types.isLocalFilesystemPath("../lemon-shared"));
    try std.testing.expect(lockfile_types.isLocalFilesystemPath("./vendor/pkg"));
    try std.testing.expect(lockfile_types.isLocalFilesystemPath("C:\\workspace\\pkg"));
    try std.testing.expect(!lockfile_types.isLocalFilesystemPath(""));
    try std.testing.expect(!lockfile_types.isLocalFilesystemPath("https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz"));
    try std.testing.expect(!lockfile_types.isLocalFilesystemPath("git+https://github.com/even7hq/lemon-shared.git"));
}

test "lockfile pattern map lookup" {
    const allocator = std.testing.allocator;

    const src =
        \\# nayr lockfile v1
        \\
        \\lodash@^4.0.0:
        \\  version: 4.17.21
        \\  resolved: https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz
        \\
    ;

    var lock = try nayr_fmt.parseSlice(allocator, src);
    defer lock.deinit(allocator);

    const entry = lock.get("lodash@^4.0.0");
    try std.testing.expect(entry != null);
    try std.testing.expectEqualStrings("4.17.21", entry.?.version);

    const missing = lock.get("lodash@^5.0.0");
    try std.testing.expect(missing == null);
}

test "lockfile semanticEqual: identical parsed lockfiles" {
    const allocator = std.testing.allocator;

    const src =
        \\# yarn lockfile v1
        \\
        \\"lodash@^4.17.0", "lodash@^4.17.21":
        \\  version "4.17.21"
        \\  resolved "https://registry.npmjs.org/lodash/-/lodash-4.17.21.tgz"
        \\  integrity sha512-deadbeef
        \\
    ;

    var lock_a = try yarn_v1.parseSlice(allocator, src);
    defer lock_a.deinit(allocator);
    var lock_b = try yarn_v1.parseSlice(allocator, src);
    defer lock_b.deinit(allocator);

    try std.testing.expect(lockfile_types.Lockfile.semanticEqual(&lock_a, &lock_b));
}

test "lockfile semanticEqual: version mismatch" {
    const allocator = std.testing.allocator;

    const src_a =
        \\# yarn lockfile v1
        \\
        \\"lodash@^4.17.0":
        \\  version "4.17.21"
        \\
    ;
    const src_b =
        \\# yarn lockfile v1
        \\
        \\"lodash@^4.17.0":
        \\  version "4.18.0"
        \\
    ;

    var lock_a = try yarn_v1.parseSlice(allocator, src_a);
    defer lock_a.deinit(allocator);
    var lock_b = try yarn_v1.parseSlice(allocator, src_b);
    defer lock_b.deinit(allocator);

    try std.testing.expect(!lockfile_types.Lockfile.semanticEqual(&lock_a, &lock_b));
}

test "LockfileEntry.isUsable: rejects empty version and package-.tgz URLs" {
    const good = lockfile_types.LockfileEntry{
        .patterns = &.{},
        .version = "1.3.0",
        .resolved = "https://registry.npmjs.org/get-intrinsic/-/get-intrinsic-1.3.0.tgz",
        .integrity = "",
    };
    try std.testing.expect(good.isUsable());

    const empty_version = lockfile_types.LockfileEntry{
        .patterns = &.{},
        .version = "",
        .resolved = "https://registry.npmjs.org/get-intrinsic/-/get-intrinsic-.tgz",
        .integrity = "",
    };
    try std.testing.expect(!empty_version.isUsable());

    const broken_url = lockfile_types.LockfileEntry{
        .patterns = &.{},
        .version = "1.3.0",
        .resolved = "https://registry.npmjs.org/foo/-/foo-.tgz",
        .integrity = "",
    };
    try std.testing.expect(!broken_url.isUsable());
}
