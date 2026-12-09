"""`d2_diagram`. Not part of the public API - `//:defs.bzl` re-exports it."""

load("@bazel_skylib//lib:paths.bzl", "paths")
load("@rules_nushell//:nu.bzl", "NU_TOOLCHAIN_TYPE", "run_nu")

_TOOLCHAIN_TYPE = str(Label("//:toolchain_type"))

# D2 picks the output format from the output file's extension, so each of
# these is both the format and the extension. mp4/webm aren't here, as they
# need FFmpeg on the machine running the action.
_FORMATS = ["svg", "png", "pdf", "pptx", "gif", "txt"]

def _d2_diagram_impl(ctx):
    d2_info = ctx.toolchains[_TOOLCHAIN_TYPE].d2_info

    fmt = ctx.attr.format
    out_name = ctx.attr.out or paths.replace_extension(ctx.file.src.basename, "." + fmt)
    if paths.split_extension(out_name)[1] != "." + fmt:
        fail("d2_diagram's `out` must end in .{} - D2 picks the format from the output's extension.".format(fmt))
    out = ctx.actions.declare_file(out_name)

    args = ctx.actions.args()
    args.add("--layout", ctx.attr.layout)
    args.add("--theme", ctx.attr.theme)
    if ctx.attr.dark_theme:
        args.add("--dark-theme", ctx.attr.dark_theme)
    if ctx.attr.sketch:
        args.add("--sketch")
    if ctx.attr.pad >= 0:
        args.add("--pad", str(ctx.attr.pad))
    args.add("--target=" + ctx.attr.target)
    args.add_all(ctx.attr.args)

    # Imports are resolved relative to `src` itself, so `deps` only need to
    # be present at their usual paths alongside it.
    args.add(ctx.file.src)
    args.add(out)

    # Run through private/render.nu, which only passes d2's output on if it
    # fails - see that script.
    run_nu(
        ctx,
        script = ctx.file._render_nu,
        outputs = [out],
        inputs = [ctx.file.src] + ctx.files.deps,
        tools = [d2_info.d2_bin],
        arguments = [d2_info.d2_bin.path, args],
        mnemonic = "D2",
        progress_message = "Rendering D2 diagram %s" % ctx.label,
    )

    return [DefaultInfo(files = depset([out]))]

d2_diagram = rule(
    implementation = _d2_diagram_impl,
    doc = """Renders a D2 source file into a diagram, as a build action - via
    `d2 --layout <layout> --theme <theme> [flags...] <src> <out>`, with the
    resolved `d2_toolchain`'s binary.

    D2 renders every format here (including PNG and PDF) itself, with no
    browser or network access. A PDF's bytes differ from one render to the
    next (D2 embeds the time it was rendered); every other format is
    reproducible.
    """,
    attrs = {
        "src": attr.label(
            mandatory = True,
            allow_single_file = [".d2"],
            doc = "The D2 source file to render.",
        ),
        "deps": attr.label_list(
            allow_files = True,
            doc = "Other files `src` imports (`...@file` or `x: @file`), or images it bundles - e.g. other `.d2` files, a `filegroup`, or a `d2_library`.",
        ),
        "format": attr.string(
            default = "svg",
            values = _FORMATS,
            doc = "Output format to render - `txt` is ASCII art.",
        ),
        "out": attr.string(
            doc = "The output's filename. Defaults to `src`'s basename with the format's extension - so set it to render the same `src` to the same format more than once in a package.",
        ),
        "layout": attr.string(
            default = "dagre",
            doc = "The layout engine, passed via `--layout` - e.g. dagre or elk.",
        ),
        "theme": attr.string(
            default = "0",
            doc = "The theme's ID or name, passed via `--theme` (see `d2 themes`).",
        ),
        "dark_theme": attr.string(
            doc = "If set, the theme to use when the viewer is in dark mode, passed via `--dark-theme`. SVG only.",
        ),
        "sketch": attr.bool(
            doc = "Renders it to look hand-drawn, via `--sketch`.",
        ),
        "pad": attr.int(
            default = -1,
            doc = "Pixels of padding around the diagram, via `--pad`. Unset (-1) leaves D2's own default, 100.",
        ),
        "target": attr.string(
            default = "*",
            doc = "Which board to render, via `--target` - e.g. '' for the root board alone, or 'layers.x.*'. Every board by default.",
        ),
        "args": attr.string_list(
            doc = "Any other flags to pass to `d2`, e.g. ['--center'].",
        ),
        "_render_nu": attr.label(default = "//:private/render.nu", allow_single_file = True),
    },
    toolchains = [_TOOLCHAIN_TYPE, NU_TOOLCHAIN_TYPE],
)
