//! Help requests after a sub-command
//!
//! `nayr --help` was the only way to get help: `nayr install --help` ran the
//! install, and in a clone or worktree that also moved global link
//! registrations. A built-in command now answers `--help` / `-h` anywhere in
//! its own arguments. `run`, `workspace` and the script fallback forward their
//! arguments to a script, so there `--help` belongs to the script.

const std = @import("std");

/// Built-in commands whose arguments are nayr's own, never a script's.
const HELP_AWARE_COMMANDS = [_][]const u8{
    "install",
    "i",
    "check",
    "global",
    "g",
    "add",
    "remove",
    "rm",
    "upgrade",
    "up",
    "audit",
    "link",
    "unlink",
    "autolink",
    "why",
    "licenses",
    "registry",
    "login",
    "logout",
    "publish",
    "pack",
    "config",
    "cache",
};

/// Tells whether a sub-command invocation asks for help instead of running.
///
/// @param cmd Sub-command (first argument after the global flags).
/// @param cmd_args Arguments after the sub-command.
/// @returns True when `cmd` is a built-in, or the bare-flags form of install
///   (`nayr --frozen-lockfile --help`), and `--help` / `-h` appears before any `--`.
pub fn wantsHelp(cmd: []const u8, cmd_args: []const []const u8) bool {
    const bare_flags_install = cmd.len > 2 and std.mem.startsWith(u8, cmd, "--");

    if (!bare_flags_install and !isHelpAwareCommand(cmd)) {
        return false;
    }

    for (cmd_args) |arg| {
        // Everything after `--` is forwarded untouched
        if (std.mem.eql(u8, arg, "--")) {
            return false;
        }

        if (isHelpFlag(arg)) {
            return true;
        }
    }

    return false;
}

/// Returns true for `--help` and `-h`.
///
/// @param arg Command-line argument.
/// @returns Whether it is a help flag.
pub fn isHelpFlag(arg: []const u8) bool {
    return std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h");
}

/// Returns true when `cmd` is one of `HELP_AWARE_COMMANDS`.
///
/// @param cmd Sub-command name.
/// @returns Whether its arguments are nayr's own.
fn isHelpAwareCommand(cmd: []const u8) bool {
    for (HELP_AWARE_COMMANDS) |known| {
        if (std.mem.eql(u8, cmd, known)) {
            return true;
        }
    }

    return false;
}
