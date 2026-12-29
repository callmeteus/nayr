//! Global Link Registry Tests
//!
//! Covers `registerNamedPackage` in both modes. `nayr install` auto-registers
//! with `.keep_existing`, so running it in a worktree or a copy of a package
//! must not move a registration that another checkout of the same package
//! owns; `nayr link` registers with `.replace` and moves it on purpose.

const std = @import("std");
const link_cmd = @import("../src/cli/link.zig");
const output = @import("../src/util/output.zig");
const platform = @import("../src/util/platform.zig");

/// Output sink that keeps the text of every message event, for assertions.
const Recorder = struct {
    messages: std.ArrayList([]u8),

    fn init(allocator: std.mem.Allocator) Recorder {
        return .{ .messages = std.ArrayList([]u8).init(allocator) };
    }

    fn deinit(self: *Recorder) void {
        for (self.messages.items) |m| self.messages.allocator.free(m);
        self.messages.deinit();
    }

    fn writer(self: *Recorder) output.Writer {
        return .{ .ptr = self, .vtable = &vtable };
    }

    /// Returns true when any recorded message contains `needle`.
    fn saw(self: *const Recorder, needle: []const u8) bool {
        for (self.messages.items) |m| {
            if (std.mem.indexOf(u8, m, needle) != null) return true;
        }
        return false;
    }

    const vtable = output.Writer.VTable{
        .emit = emit,
        .flush = noop,
        .deinit = noop,
        .is_verbose = notVerbose,
    };

    fn emit(ptr: *anyopaque, event: output.Event) void {
        const self: *Recorder = @ptrCast(@alignCast(ptr));
        const text = switch (event) {
            .info, .warning, .err, .debug => |m| m,
            else => return,
        };
        const copy = self.messages.allocator.dupe(u8, text) catch return;
        self.messages.append(copy) catch self.messages.allocator.free(copy);
    }

    fn noop(_: *anyopaque) void {}

    fn notVerbose(_: *anyopaque) bool {
        return false;
    }
};

/// Writes `<dir>/package.json` declaring `name`.
fn writePackage(tmp: *std.testing.TmpDir, dir: []const u8, name: []const u8) !void {
    try tmp.dir.makePath(dir);

    var buf: [256]u8 = undefined;
    const manifest = try std.fmt.bufPrint(&buf, "{{\"name\":\"{s}\",\"version\":\"1.0.0\"}}", .{name});
    const path = try std.fmt.bufPrint(buf[200..], "{s}/package.json", .{dir});

    try tmp.dir.writeFile(.{ .sub_path = path, .data = manifest });
}

/// Returns where `<links>/@scope/pkg` points, owned by the caller.
fn registeredTarget(allocator: std.mem.Allocator, links: []const u8) ![]const u8 {
    const link_path = try std.fs.path.join(allocator, &.{ links, "@scope", "pkg" });
    defer allocator.free(link_path);

    return platform.readSymlinkAbsolute(allocator, link_path);
}

/// Absolute paths of the fixture: the links dir, the main checkout and a worktree of `@scope/pkg`.
const Fixture = struct {
    links: []u8,
    main: []u8,
    worktree: []u8,

    fn init(allocator: std.mem.Allocator, tmp: *std.testing.TmpDir) !Fixture {
        try tmp.dir.makePath("links");
        try writePackage(tmp, "main", "@scope/pkg");
        try writePackage(tmp, "worktree", "@scope/pkg");

        const root = try tmp.dir.realpathAlloc(allocator, ".");
        defer allocator.free(root);

        return .{
            .links = try std.fs.path.join(allocator, &.{ root, "links" }),
            .main = try std.fs.path.join(allocator, &.{ root, "main" }),
            .worktree = try std.fs.path.join(allocator, &.{ root, "worktree" }),
        };
    }

    fn deinit(self: *Fixture, allocator: std.mem.Allocator) void {
        allocator.free(self.links);
        allocator.free(self.main);
        allocator.free(self.worktree);
    }
};

test "registerNamedPackage: first registration points the link at the directory" {
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var fx = try Fixture.init(allocator, &tmp);
    defer fx.deinit(allocator);
    var rec = Recorder.init(allocator);
    defer rec.deinit();

    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.main, fx.links, .keep_existing, rec.writer());

    const target = try registeredTarget(allocator, fx.links);
    defer allocator.free(target);
    try std.testing.expectEqualStrings(fx.main, target);
    try std.testing.expect(rec.saw("registered: @scope/pkg"));
}

test "registerNamedPackage: install in a worktree keeps the registration of the main checkout" {
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var fx = try Fixture.init(allocator, &tmp);
    defer fx.deinit(allocator);
    var rec = Recorder.init(allocator);
    defer rec.deinit();

    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.main, fx.links, .replace, rec.writer());
    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.worktree, fx.links, .keep_existing, rec.writer());

    const target = try registeredTarget(allocator, fx.links);
    defer allocator.free(target);
    try std.testing.expectEqualStrings(fx.main, target);
    try std.testing.expect(rec.saw("kept @scope/pkg"));
    try std.testing.expect(rec.saw("run `nayr link`"));
}

test "registerNamedPackage: nayr link in a worktree moves the registration on purpose" {
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var fx = try Fixture.init(allocator, &tmp);
    defer fx.deinit(allocator);
    var rec = Recorder.init(allocator);
    defer rec.deinit();

    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.main, fx.links, .replace, rec.writer());
    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.worktree, fx.links, .replace, rec.writer());

    const target = try registeredTarget(allocator, fx.links);
    defer allocator.free(target);
    try std.testing.expectEqualStrings(fx.worktree, target);
}

test "registerNamedPackage: install replaces a registration whose directory was deleted" {
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var fx = try Fixture.init(allocator, &tmp);
    defer fx.deinit(allocator);
    var rec = Recorder.init(allocator);
    defer rec.deinit();

    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.main, fx.links, .replace, rec.writer());
    try tmp.dir.deleteTree("main");
    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.worktree, fx.links, .keep_existing, rec.writer());

    const target = try registeredTarget(allocator, fx.links);
    defer allocator.free(target);
    try std.testing.expectEqualStrings(fx.worktree, target);
}

test "registerNamedPackage: install replaces a registration whose directory now holds another package" {
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var fx = try Fixture.init(allocator, &tmp);
    defer fx.deinit(allocator);
    var rec = Recorder.init(allocator);
    defer rec.deinit();

    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.main, fx.links, .replace, rec.writer());
    try writePackage(&tmp, "main", "@scope/other");
    try link_cmd.registerNamedPackage(allocator, "@scope/pkg", fx.worktree, fx.links, .keep_existing, rec.writer());

    const target = try registeredTarget(allocator, fx.links);
    defer allocator.free(target);
    try std.testing.expectEqualStrings(fx.worktree, target);
}
