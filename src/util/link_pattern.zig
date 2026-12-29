//! Package-name patterns for linked packages.
//!
//! Shared by the `.nayrrc [links]` auto-link in `nayr install` and by
//! `nayr check --linked`, so both read a pattern the same way.

const std = @import("std");

/// Returns true when `pkg_name` matches any of the auto-link glob patterns.
///
/// Supported pattern forms:
///   `@scope/*`  - matches any package under that scope
///   `@scope/x`  - exact match (degenerate case, same as a literal name)
///
/// @param pkg_name Package name such as `@lemon/shared`.
/// @param patterns Patterns in either form.
/// @returns Whether at least one pattern matches.
pub fn matchesAny(pkg_name: []const u8, patterns: []const []const u8) bool {
    for (patterns) |pat| {
        // Wildcard: "@scope/*" matches any "@scope/<anything>"
        if (std.mem.endsWith(u8, pat, "/*")) {
            const prefix = pat[0 .. pat.len - 1]; // "@scope/"
            if (std.mem.startsWith(u8, pkg_name, prefix)) return true;
        } else {
            // Exact match.
            if (std.mem.eql(u8, pkg_name, pat)) return true;
        }
    }
    return false;
}
