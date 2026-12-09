"""`d2_fmt_test`. Not part of the public API - `//:defs.bzl` re-exports it."""

load("@rules_nushell//:nu.bzl", "NU_LAUNCHER_ATTRS", "NU_TOOLCHAIN_TYPE", "nu_launcher", "rlocation_path")

_TOOLCHAIN_TYPE = str(Label("//:toolchain_type"))
_TEST_TEMPLATE = Label("//:private/fmt_test_runner_template.nu")

def _d2_fmt_test_impl(ctx):
    d2_bin = ctx.toolchains[_TOOLCHAIN_TYPE].d2_info.d2_bin

    script = ctx.actions.declare_file(ctx.label.name + "_runner.nu")
    ctx.actions.expand_template(
        template = ctx.file._test_template,
        output = script,
        substitutions = {
            "%{d2_bin_rlocation}%": rlocation_path(ctx, d2_bin),
            "%{src_rlocations_json}%": json.encode([rlocation_path(ctx, f) for f in ctx.files.srcs]),
        },
    )

    launcher = nu_launcher(ctx, script)
    runfiles = launcher.runfiles.merge(ctx.runfiles(files = [d2_bin] + ctx.files.srcs))

    return [DefaultInfo(executable = launcher.executable, runfiles = runfiles)]

d2_fmt_test = rule(
    implementation = _d2_fmt_test_impl,
    test = True,
    doc = """Checks that every file in `srcs` is formatted the way `d2 fmt`
    would format it, via `d2 fmt --check <srcs...>`, as a real `bazel test`.
    """,
    attrs = {
        "srcs": attr.label_list(
            mandatory = True,
            allow_files = [".d2"],
            doc = "The .d2 files to check - files, filegroups, or `d2_library` targets (checking their files and their deps' too).",
        ),
        "_test_template": attr.label(default = _TEST_TEMPLATE, allow_single_file = True),
    } | NU_LAUNCHER_ATTRS,
    toolchains = [_TOOLCHAIN_TYPE, NU_TOOLCHAIN_TYPE],
)
