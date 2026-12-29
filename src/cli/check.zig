//! `nayr check` - lockfile coverage check (Yarn Classic `yarn check` parity)
//!
//! Fails when a dependency declared in package.json (root or workspaces) has
//! no entry in nayr.lock, or in yarn.lock when there is no nayr.lock. It reads
//! no network and no node_modules, so CI can run it on every pull request:
//! a package.json change committed without the lockfile fails right there,
//! instead of every later install resolving it again on its own.
//!
//! Packages in the global link registry are skipped, as `nayr install` does.
//! Where that registry does not exist (CI), `--linked <pattern>` marks the
//! packages that every real install links (`--linked '@scope/*'`).

const std = @import("std");
const output = @import("../util/output.zig");
const frozen_lockfile = @import("../core/frozen_lockfile.zig");

/// Runs `nayr check`.
///
/// @param allocator Allocator for the parsed patterns.
/// @param args Arguments after `check`: `--linked <pattern>` (repeatable), `--linked=<pattern>`, `--production`.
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
        "checking the lockfile in {s} ({d} --linked patterns, production={})",
        .{ cwd, patterns.items.len, production },
    );
    defer allocator.free(debug_msg);
    writer.emit(.{ .debug = debug_msg });

    frozen_lockfile.FrozenLockfile.validateManifests(allocator, cwd, .{
        .production = production,
        .linked_patterns = patterns.items,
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
