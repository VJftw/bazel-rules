"""D2 toolchain: a specific `d2` binary."""

D2Info = provider(
    doc = "Information about a specific d2 binary.",
    fields = {
        "d2_bin": "File: the d2 executable.",
        "version": "String: the d2 version.",
    },
)

def _d2_toolchain_impl(ctx):
    return [
        platform_common.ToolchainInfo(
            d2_info = D2Info(
                d2_bin = ctx.executable.d2_bin,
                version = ctx.attr.version,
            ),
        ),
    ]

d2_toolchain = rule(
    implementation = _d2_toolchain_impl,
    attrs = {
        "d2_bin": attr.label(
            executable = True,
            allow_single_file = True,
            cfg = "exec",
            mandatory = True,
        ),
        "version": attr.string(mandatory = True),
    },
)
