//! Help Request Tests
//!
//! `nayr install --help` used to run a real install. These cases pin which
//! invocations answer with help and which keep forwarding `--help` to a script.

const std = @import("std");
const help_request = @import("../src/cli/help_request.zig");

test "wantsHelp: built-in commands answer --help and -h anywhere in their arguments" {
    try std.testing.expect(help_request.wantsHelp("install", &.{"--help"}));
    try std.testing.expect(help_request.wantsHelp("install", &.{ "--ignore-scripts", "-h" }));
    try std.testing.expect(help_request.wantsHelp("i", &.{"--help"}));
    try std.testing.expect(help_request.wantsHelp("add", &.{ "lodash", "--help" }));
    try std.testing.expect(help_request.wantsHelp("check", &.{"--help"}));
    try std.testing.expect(help_request.wantsHelp("link", &.{"-h"}));
}

test "wantsHelp: the bare-flags form of install answers --help" {
    try std.testing.expect(help_request.wantsHelp("--frozen-lockfile", &.{"--help"}));
}

test "wantsHelp: built-in commands without a help flag run as usual" {
    try std.testing.expect(!help_request.wantsHelp("install", &.{}));
    try std.testing.expect(!help_request.wantsHelp("install", &.{"--frozen-lockfile"}));
    try std.testing.expect(!help_request.wantsHelp("add", &.{"help"}));
}

test "wantsHelp: --help after `--` is forwarded, not taken as a help request" {
    try std.testing.expect(!help_request.wantsHelp("install", &.{ "--", "--help" }));
}

test "wantsHelp: run, workspace and scripts keep --help for the script" {
    try std.testing.expect(!help_request.wantsHelp("run", &.{ "build", "--help" }));
    try std.testing.expect(!help_request.wantsHelp("workspace", &.{ "pkg", "build", "--help" }));
    try std.testing.expect(!help_request.wantsHelp("build", &.{"--help"}));
}
