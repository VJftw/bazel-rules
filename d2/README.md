# rules_d2

A small Bazel module providing hermetic `d2_diagram` (renders a
[D2](https://d2lang.com/) source into a diagram), `d2_library` (a reusable,
transitively-composable set of D2 files to import) and `d2_fmt_test` (checks
files are formatted as `d2 fmt` would, as a real `bazel test`) rules.

## Quickstart

In your `.bazelrc`:

```
common --registry=https://raw.githubusercontent.com/VJftw/bazel-rules/main/registry/
common --registry=https://bcr.bazel.build
```

In your root `MODULE.bazel`:

```starlark
bazel_dep(name = "rules_d2", version = "0.1.0")

# Optional - rules_d2 requests a default version (the newest it
# mirrors) and registers the toolchains itself. See Usage below.
d2 = use_extension("@rules_d2//:extensions.bzl", "d2")
d2.version(version = "0.11.0")  # see Checksum mirror below for why no sha256
```

In a `BUILD.bazel` next to your `.d2` files:

```starlark
load("@rules_d2//:defs.bzl", "d2_diagram", "d2_fmt_test")

d2_diagram(
    name = "architecture",
    src = "architecture.d2",
    layout = "elk",
)

d2_fmt_test(
    name = "fmt_test",
    srcs = ["architecture.d2"],
)
```

```console
$ bazel build //:architecture
$ bazel test //:fmt_test
```

See [Usage](#usage) below for `d2_library` and the full
BCR/`git_override`/local dev options.

## Contents

- [Rules](#rules)
- [Usage](#usage)
- [Supported platforms](#supported-platforms)
- [Checksum mirror](#checksum-mirror)
- [Layout](#layout)

## Rules

- **`d2_diagram`**: renders `src` via `d2 --layout <layout> --theme <theme>
  [flags...] <src> <out>`, to `<src's basename>.<format>` (or `out`).
  `format` is one of `svg` (the default), `png`, `pdf`, `pptx`, `gif` or
  `txt` (ASCII art) - D2 renders all of them itself, with no browser or
  network access. `layout`, `theme`, `dark_theme`, `sketch`, `pad` and
  `target` are D2's own flags of the same names, and `args` passes any
  others. Imports (`...@file`, `x: @file`) are resolved relative to `src`,
  as when running D2 directly - list the files or `d2_library` targets it
  imports in `deps`. A PDF's bytes differ from one render to the next (D2
  embeds the time it was rendered); every other format is reproducible.
- **`d2_library`**: a set of D2 files (e.g. shared classes, variables or
  styles) for diagrams and other libraries to import. Its own `deps`
  compose transitively, so a diagram only lists the libraries it imports
  directly.
- **`d2_fmt_test`**: runs `d2 fmt --check <srcs...>` as a real `bazel test`
  - passes iff every file is formatted the way `d2 fmt` would format it.
  `srcs` can include `d2_library` targets, checking their files (and their
  deps') too.

D2 reports its success on stderr for every diagram, with no flag to turn
that off, so `d2_diagram` runs it through `private/render.nu` (via the
hermetic `nu` from `rules_nushell`), which only passes D2's output on if it
fails.

## Usage

This module doesn't need a [Bazel Central Registry](https://registry.bazel.build/)
release to be consumable as a plain `bazel_dep` - the
[bazel-rules](https://github.com/VJftw/bazel-rules) repo this lives in
self-hosts a real module registry at `registry/`, updated on every release
(see its own README's "Consuming a module from here directly"). Add to your
`.bazelrc`:

```
common --registry=https://raw.githubusercontent.com/VJftw/bazel-rules/main/registry/
common --registry=https://bcr.bazel.build
```

Then, in your root `MODULE.bazel` (works the same whether resolved from that
registry or, later, from BCR directly):

```starlark
bazel_dep(name = "rules_d2", version = "0.1.0")

# Optional - see below.
d2 = use_extension("@rules_d2//:extensions.bzl", "d2")
d2.version(
    version = "0.11.0",  # see https://github.com/d2lang/d2/releases
    sha256 = {...},  # optional for any version in the checksum mirror
)
```

Before this module has a BCR release, or to develop against an unreleased
change, use a `git_override` (pinned to a commit) or, for a local checkout of
this repo, a `local_path_override` instead of the `bazel_dep` version above -
both need the same `strip_prefix`/`path` pointing at this module's own
`d2/` subdirectory, since this repo is a monorepo of multiple modules:

```starlark
bazel_dep(name = "rules_d2", version = "0.1.0")

# Option A: pin to a commit on the bazel-rules repo.
git_override(
    module_name = "rules_d2",
    remote = "https://github.com/VJftw/bazel-rules.git",
    commit = "<commit-sha>",
    strip_prefix = "d2",
)

# Option B: a local checkout of VJftw/bazel-rules, e.g. for developing
# rules_d2 itself alongside a consumer.
local_path_override(
    module_name = "rules_d2",
    path = "../bazel-rules/d2",
)
```

Only one D2 version is active in a build. `rules_d2` itself requests a default
- the newest version in its checksum mirror, moved to each new release as it's
mirrored - and registers the toolchains, so no `d2.version` is needed at all.
The root module may declare `d2.version` at most once, and its request always
wins. Any other module's request is ignored, so a dependency can't
unilaterally change what version the rest of your build renders diagrams with.

In `BUILD.bazel` files next to your `.d2` files:

```starlark
load("@rules_d2//:defs.bzl", "d2_diagram", "d2_library")

# shared/BUILD.bazel
d2_library(
    name = "classes",
    srcs = ["classes.d2"],  # e.g. `...@colors` - imports colors.d2
    deps = [":colors"],
    visibility = ["//visibility:public"],
)

d2_library(
    name = "colors",
    srcs = ["colors.d2"],
)

# BUILD.bazel - architecture.d2 starts with `...@shared/classes`.
d2_diagram(
    name = "architecture_png",
    src = "architecture.d2",
    format = "png",
    theme = "Terminal",
    sketch = True,
    deps = ["//shared:classes"],
)
```

`bazel build //:architecture_png` produces `architecture.png`.

## Supported platforms

`linux_amd64`, `linux_arm64`, `darwin_amd64`, `darwin_arm64`,
`windows_amd64`, `windows_arm64` - see `_PLATFORMS` in `extensions.bzl`.
Each gets its own `@d2_platform_<platform>` repository (that platform's
release archive, extracted); the `@d2` hub's `toolchain()`s just alias into
whichever of these Bazel's toolchain resolution actually needs, so a given
build only ever downloads the one matching its exec platform. Windows
is verified by CI (the examples' `bazel test //...` runs on
`windows-latest`).

## Checksum mirror

`d2.version(version = "0.11.0")` needs no `sha256` at all -
`private/versions.bzl` is a generated `D2_VERSIONS` dict (version ->
platform -> sha256) covering every D2 release from 0.8.2 (the first to
publish a `SHA256SUMS` file), and `extensions.bzl` falls back to it for any
platform a `.version()` tag doesn't supply a checksum for itself. An
explicit `sha256` on the tag still always takes precedence, e.g. for an
older version, or one newer than the last mirror refresh.

Regenerate it with:

```console
$ cd .github && bazel run //scripts:mirror -- d2
```

Plain HTTPS-fetched from D2's own `SHA256SUMS` release asset, not
signature-verified - D2 doesn't sign it. See `.github/scripts/mirrors/d2.nu`
in the bazel-rules repo for more.

## Layout

- `toolchain.bzl` - `D2Info`/`d2_toolchain` (a d2 binary).
- `BUILD.bazel` - the `toolchain_type`.
- `extensions.bzl` - the `d2` module extension; generates the `@d2` hub
  repo (`toolchain()` aliases per platform) and, per platform, a
  `@d2_platform_<platform>` repo (the real `d2_toolchain`, lazily fetched
  only when that platform's toolchain is actually selected) from the
  `.version()` tag.
- `defs.bzl` - the public API: re-exports `d2_diagram`/`d2_library`/
  `d2_fmt_test` (and `D2LibraryInfo`) from `private/`.
  - `private/diagram.bzl` - `d2_diagram`'s rule + implementation.
  - `private/render.nu` - runs d2 for `d2_diagram`, only passing its output
    on if it fails; run via the resolved `nu`, not a shell.
  - `private/library.bzl` - `d2_library`'s rule + `D2LibraryInfo`.
  - `private/fmt_test.bzl` - `d2_fmt_test`'s rule + implementation.
  - `private/fmt_test_runner_template.nu` - template for `d2_fmt_test`'s
    entry point; resolves the d2 binary and every src via runfiles, then
    runs `d2 fmt --check`.
  - `private/versions.bzl` - generated `D2_VERSIONS` checksum mirror, see
    Checksum mirror above.
- `examples/` - renders a diagram to SVG, PNG, PDF and ASCII art, another
  importing a `d2_library` (which imports another), checks every file's
  formatting (`fmt_test`) and checks the outputs (`outputs_test`, a
  `nu_test`). Its own separate Bazel module (module name
  `rules_d2_examples`, listed in this directory's `.bazelignore`),
  consuming `rules_d2` via `bazel_dep` + `local_path_override`. It's also
  what `.bcr/d2/presubmit.yml` runs against a released version. Build/test
  it by `cd`ing in first: `cd examples && bazel test //...`.
