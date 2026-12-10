"""`hugo_preview`. Not part of the public API - `hugo_site` creates one as `<name>_hugo`."""

load("@rules_nushell//:nu.bzl", "NU_LAUNCHER_ATTRS", "NU_TOOLCHAIN_TYPE", "nu_launcher", "rlocation_path")

_TOOLCHAIN_TYPE = str(Label("//:toolchain_type"))

def _staging_relpath(file):
    # Like short_path, but without the "../repo/" external-repo prefix.
    if file.short_path.startswith("../"):
        return file.short_path[len("../"):]
    return file.short_path

def _hugo_preview_impl(ctx):
    hugo_bin = ctx.toolchains[_TOOLCHAIN_TYPE].hugo_info.hugo_bin
    files = [ctx.file.config] + ctx.files.srcs

    # Source files from this workspace are symlinked from it at runtime (see
    # preview_template.nu); everything else - other rules' outputs, and
    # files from other repositories - is copied from the runfiles.
    manifest = ctx.actions.declare_file(ctx.label.name + "_preview_manifest.json")
    ctx.actions.write(output = manifest, content = json.encode([
        {
            "rlocation": rlocation_path(ctx, f),
            "source": f.is_source and not f.short_path.startswith("../"),
            "stage": _staging_relpath(f),
        }
        for f in files
    ]))

    config_path = _staging_relpath(ctx.file.config)
    site = config_path.rpartition("/")[0]

    script = ctx.actions.declare_file(ctx.label.name + "_preview.nu")
    ctx.actions.expand_template(
        template = ctx.file._template,
        output = script,
        substitutions = {
            "%{hugo_rlocation}%": rlocation_path(ctx, hugo_bin),
            "%{label}%": str(ctx.label),
            "%{manifest_rlocation}%": rlocation_path(ctx, manifest),
            "%{site}%": site,
        },
    )
    launcher = nu_launcher(ctx, script)

    return [DefaultInfo(
        executable = launcher.executable,
        runfiles = launcher.runfiles.merge(ctx.runfiles(files = [hugo_bin, manifest] + files)),
    )]

hugo_preview = rule(
    implementation = _hugo_preview_impl,
    executable = True,
    doc = """Runs the toolchain's `hugo` against a site, for `bazel run` -
    e.g. `bazel run //path:<name>_hugo -- server` for a live-reloading local
    preview, or any other one-off `hugo` subcommand.

    Builds `srcs`, then stages the site in a temporary directory: the site's
    own top-level directories and config are symlinked to the workspace (so
    editing them live-reloads, and `hugo new` writes to the real files), and
    other rules' outputs are copied in. A top-level directory holding any of
    those outputs is copied as a whole instead, so its source files don't
    live-reload, and changed outputs need the target run again. See
    private/preview_template.nu.
    """,
    attrs = dict({
        "config": attr.label(
            mandatory = True,
            allow_single_file = [".toml", ".yaml", ".yml", ".json"],
            doc = "The site's root Hugo config file - as `hugo_build`'s.",
        ),
        "srcs": attr.label_list(
            allow_files = True,
            doc = "Every other file the site needs - as `hugo_build`'s.",
        ),
        "_template": attr.label(default = "//:private/preview_template.nu", allow_single_file = True),
    }, **NU_LAUNCHER_ATTRS),
    toolchains = [_TOOLCHAIN_TYPE, NU_TOOLCHAIN_TYPE],
)
