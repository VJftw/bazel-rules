# Template for a `d2_fmt_test`'s `bazel test` entry point.
#
# Expanded (via `ctx.actions.expand_template`, substituting the `%{...}%`
# tokens below) by fmt_test.bzl, and run by the test's nu_launcher (see
# `@rules_nushell//:nu.bzl`). Resolves the d2 binary and every src's real
# runtime path via runfiles, then runs `d2 fmt --check <srcs...>`, whose
# exit code becomes the test's own.

use runfiles.nu

const D2_BIN_RLOCATION = "%{d2_bin_rlocation}%"

def main [] {
    let src_rlocations = (r###'%{src_rlocations_json}%'### | from json)

    let d2_bin = (runfiles rlocation $D2_BIN_RLOCATION)
    let srcs = ($src_rlocations | each {|path| runfiles rlocation $path })
    ^$d2_bin fmt --check ...$srcs
}
