"""`d2_library`. Not part of the public API - `//:defs.bzl` re-exports it."""

D2LibraryInfo = provider(
    doc = "A reusable set of D2 files, plus the transitive files of any `deps`.",
    fields = {
        "transitive_srcs": "depset[File]: this library's own srcs, plus the transitive srcs of every dep.",
    },
)

def _d2_library_impl(ctx):
    transitive_srcs = depset(
        direct = ctx.files.srcs,
        transitive = [dep[D2LibraryInfo].transitive_srcs for dep in ctx.attr.deps],
    )
    return [
        D2LibraryInfo(transitive_srcs = transitive_srcs),
        DefaultInfo(files = transitive_srcs),
    ]

d2_library = rule(
    implementation = _d2_library_impl,
    doc = """A reusable set of D2 files (e.g. shared classes, variables or
    styles), imported (`...@file` or `x: @file`) by one or more `d2_diagram`
    targets, that can itself import another `d2_library`'s files via `deps`.

    Unlike a plain `filegroup`, a `deps` chain composes transitively - a
    diagram only needs to list the libraries it imports directly, not every
    file they import in turn. A `d2_diagram`'s (or `d2_fmt_test`'s) own
    `deps`/`srcs` accept a `d2_library` target directly (via its
    `DefaultInfo.files`, already the full transitive set), the same as a
    plain file or `filegroup`.
    """,
    attrs = {
        "srcs": attr.label_list(
            allow_files = [".d2"],
            doc = "This library's own D2 files.",
        ),
        "deps": attr.label_list(
            providers = [D2LibraryInfo],
            doc = "Other `d2_library` targets this library's own `srcs` import.",
        ),
    },
)
