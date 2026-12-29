//! `nayr check` - lockfile coverage check (Yarn Classic `yarn check` parity)
//!
//! Fails when a dependency declared in package.json (root or workspaces) has
//! no entry in nayr.lock, or in yarn.lock when there is no nayr.lock. It reads
//! no network and no node_modules, so CI can run it on every pull request:
//! a package.json change committed without the lockfile fails right there,
//! instead of every later install resolving it again on its own.
//!
//! Packages in the global link registry are not looked up in the lockfile, as
//! `nayr install` does. Where that registry does not exist (CI), `--linked <pattern>`
//! marks the packages that every real install links (`--linked '@scope/*'`).
//!
//! Install still writes the runtime dependencies of a linked package into the
//! lockfile, so when the checkout folder is known (a registry entry, or
//! `--linked-dir <path>` in CI) the check reads its package.json and requires
//! those ranges too. A pattern from `--linked` has no folder and stays skipped.

const std = @import("std");
const output = @import("../util/output.zig");
const frozen_lockfile = @import("../core/frozen_lockfile.zig");

/// Runs `nayr check`.
///
/// @param allocator Allocator for the parsed patterns and folders.
/// @param args Arguments after `check`: `--linked <pattern>` (repeatable), `--linked=<pattern>`,
///   `--linked-dir <path>` (repeatable), `--linked-dir=<path>`, `--production`.
/// @param cwd Project root.
/// @param writer Output sink.
/// @returns Nothing, `error.LockfileOutOfSync` when the lockfile misses a dependency,
///   or `error.InvalidArgument` for an unknown or incomplete argument.
pub fn run(
    allocator: std.mem.Allocator,
    args: []const []const u8,
    cwd: []const u8,
    writer: output.Writer,
) !void {
    var patterns = std.ArrayList([]const u8).init(allocator);
    defer patterns.deinit();

    // Absolute folders, resolved against the project root
    var linked_dirs = std.ArrayList([]const u8).init(allocator);
    defer {
        for (linked_dirs.items) |dir| allocator.free(dir);
        linked_dirs.deinit();
    }

    var production = false;
    var i: usize = 0;

    while (i < args.len) : (i += 1) {
        const arg = args[i];

        if (std.mem.eql(u8, arg, "--linked")) {
            // The pattern is the next argument
            if (i + 1 >= args.len) {
                writer.emit(.{ .err = "--linked needs a pattern, such as '@scope/*'" });
                return error.InvalidArgument;
            }

            i += 1;
            try patterns.append(args[i]);
        } else if (std.mem.startsWith(u8, arg, "--linked=")) {
            try patterns.append(arg["--linked=".len..]);
        } else if (std.mem.eql(u8, arg, "--linked-dir")) {
            // The folder is the next argument
            if (i + 1 >= args.len) {
                writer.emit(.{ .err = "--linked-dir needs the folder of a package checkout" });
                return error.InvalidArgument;
            }

            i += 1;
            try appendResolvedDir(allocator, &linked_dirs, cwd, args[i]);
        } else if (std.mem.startsWith(u8, arg, "--linked-dir=")) {
            try appendResolvedDir(allocator, &linked_dirs, cwd, arg["--linked-dir=".len..]);
        } else if (std.mem.eql(u8, arg, "--production") or std.mem.eql(u8, arg, "--prod")) {
            production = true;
        } else {
            const msg = try std.fmt.allocPrint(allocator, "unknown argument for check: {s}", .{arg});
            defer allocator.free(msg);
            writer.emit(.{ .err = msg });
            return error.InvalidArgument;
        }
    }

    const debug_msg = try std.fmt.allocPrint(
        allocator,
        "checking the lockfile in {s} ({d} --linked patterns, {d} --linked-dir folders, production={})",
        .{ cwd, patterns.items.len, linked_dirs.items.len, production },
    );
    defer allocator.free(debug_msg);
    writer.emit(.{ .debug = debug_msg });

    frozen_lockfile.FrozenLockfile.validateManifests(allocator, cwd, .{
        .production = production,
        .linked_patterns = patterns.items,
        .linked_dirs = linked_dirs.items,
        .command = .check,
    }, writer) catch |err| {
        // The detail line naming the missing dependency was already emitted
        if (err == error.FrozenLockfileChanged) {
            return error.LockfileOutOfSync;
        }

        return err;
    };

    writer.emit(.{ .info = "the lockfile covers every dependency in package.json" });
}

/// Resolves a `--linked-dir` argument against the project root and keeps it.
///
/// @param allocator Owns the resolved path, which `linked_dirs` keeps.
/// @param linked_dirs Folders collected so far.
/// @param cwd Project root that a relative folder is resolved against.
/// @param dir Folder as given on the command line.
/// @returns Nothing.
fn appendResolvedDir(
    allocator: std.mem.Allocator,
    linked_dirs: *std.ArrayList([]const u8),
    cwd: []const u8,
    dir: []const u8,
) !void {
    const resolved = try std.fs.path.resolve(allocator, &.{ cwd, dir });
    errdefer allocator.free(resolved);
    try linked_dirs.append(resolved);
}
