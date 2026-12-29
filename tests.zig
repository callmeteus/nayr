//! nayr test runner
//!
//! Root file for the test suite. Imports all test sub-files so that `zig build
//! test` discovers every test block in the project.
//!
//! The module root for tests is the workspace root, so test sub-files may use
//! `@import("src/...")` to access source modules.

comptime {
    _ = @import("tests/io_trace_test.zig");
    _ = @import("tests/semver_test.zig");
    _ = @import("tests/lockfile_test.zig");
    _ = @import("tests/resolver_test.zig");
    _ = @import("tests/hoister_test.zig");
    _ = @import("tests/scripts_test.zig");
    _ = @import("tests/fs_test.zig");
    _ = @import("tests/integrity_test.zig");
    _ = @import("tests/lifecycle_state_test.zig");
    _ = @import("tests/link_registry_test.zig");
    _ = @import("tests/help_request_test.zig");
    _ = @import("tests/check_test.zig");
}
