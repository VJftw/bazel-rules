"""Module extension that fetches the `d2` binary and registers it as a toolchain.

The same per-platform lazy-fetch design as rules_opa's: a `toolchain()` is
registered for every supported platform, but D2 is only downloaded for
whichever platform Bazel's toolchain resolution actually selects for a given
target's exec platform. D2 publishes a `.tar.gz` per platform, with the
binary at `d2-v<version>/bin/d2` (`d2.exe` on Windows).
"""

load("//:private/versions.bzl", "D2_VERSIONS")

_PLATFORMS = {
    "linux_amd64": ["@platforms//os:linux", "@platforms//cpu:x86_64"],
    "linux_arm64": ["@platforms//os:linux", "@platforms//cpu:arm64"],
    "darwin_amd64": ["@platforms//os:macos", "@platforms//cpu:x86_64"],
    "darwin_arm64": ["@platforms//os:macos", "@platforms//cpu:arm64"],
    "windows_amd64": ["@platforms//os:windows", "@platforms//cpu:x86_64"],
    "windows_arm64": ["@platforms//os:windows", "@platforms//cpu:arm64"],
}

# D2's own `<os>-<arch>` naming in its release asset names.
_ASSET_PLATFORMS = {
    "linux_amd64": "linux-amd64",
    "linux_arm64": "linux-arm64",
    "darwin_amd64": "macos-amd64",
    "darwin_arm64": "macos-arm64",
    "windows_amd64": "windows-amd64",
    "windows_arm64": "windows-arm64",
}

_DEFAULT_URL_TEMPLATE = "https://github.com/d2lang/d2/releases/download/v{version}/{asset}"

_TOOLCHAIN_BZL = str(Label("//:toolchain.bzl"))
_TOOLCHAIN_TYPE = str(Label("//:toolchain_type"))

def _bin_name(platform):
    return "d2.exe" if platform.startswith("windows_") else "d2"

def _platform_repo_name(platform):
    """The apparent name of the per-platform repo that downloads `platform`'s binary."""
    return "d2_platform_{}".format(platform)

def _d2_repo_impl(rctx):
    lines = [
        "package(default_visibility = [\"//visibility:public\"])",
        "",
    ]

    for platform, constraints in _PLATFORMS.items():
        repo = _platform_repo_name(platform)
        constraints_str = ", ".join(["\"%s\"" % c for c in constraints])

        lines.append("toolchain(")
        lines.append("    name = \"d2_{}_toolchain\",".format(platform))
        lines.append("    toolchain = \"@{}//:d2_toolchain\",".format(repo))
        lines.append("    toolchain_type = \"{}\",".format(_TOOLCHAIN_TYPE))
        lines.append("    exec_compatible_with = [{}],".format(constraints_str))
        lines.append(")")
        lines.append("")

    rctx.file("BUILD.bazel", "\n".join(lines))

_d2_repo = repository_rule(
    implementation = _d2_repo_impl,
    attrs = {
        "version": attr.string(mandatory = True),
    },
    doc = "Hub repository: registers a toolchain() per supported platform, " +
          "aliasing into the real target living in that platform's own " +
          "repository (see _d2_platform_repo) - never downloads anything " +
          "itself, so fetching it is always cheap.",
)

def _d2_platform_repo_impl(rctx):
    platform = rctx.attr.platform
    version = rctx.attr.version
    asset = "d2-v{}-{}.tar.gz".format(version, _ASSET_PLATFORMS[platform])
    url = (rctx.attr.url_template or _DEFAULT_URL_TEMPLATE).format(version = version, platform = platform, asset = asset)
    bin_name = _bin_name(platform)

    rctx.download_and_extract(
        url = url,
        output = ".",
        sha256 = rctx.attr.sha256.get(platform, ""),
        type = "tar.gz",
        stripPrefix = "d2-v{}".format(version),
    )

    rctx.file("BUILD.bazel", """\
package(default_visibility = ["//visibility:public"])

load("{toolchain_bzl}", "d2_toolchain")

d2_toolchain(
    name = "d2_toolchain",
    d2_bin = "bin/{bin_name}",
    version = "{version}",
)
""".format(toolchain_bzl = _TOOLCHAIN_BZL, bin_name = bin_name, version = version))

_d2_platform_repo = repository_rule(
    implementation = _d2_platform_repo_impl,
    attrs = {
        "platform": attr.string(mandatory = True),
        "version": attr.string(mandatory = True),
        "sha256": attr.string_dict(),
        "url_template": attr.string(),
    },
    doc = "Downloads the requested d2 release archive for a single " +
          "platform. One of these is registered per supported platform, " +
          "but Bazel only actually fetches the one(s) whose toolchains the " +
          "current build's toolchain resolution selects.",
)

def _d2_ext_impl(module_ctx):
    # The root module's own request applies - it may declare at most one.
    # If it declares none, this module's own request (in its MODULE.bazel,
    # kept at the newest mirrored version) applies instead. Any other
    # module's request is ignored, the same way a library dependency can't
    # unilaterally decide what version every consumer's build renders diagrams with.
    tag = None
    default_tag = None
    for mod in module_ctx.modules:
        for t in mod.tags.version:
            if mod.is_root:
                if tag != None:
                    fail("d2.version was declared more than once by the root module - only one is allowed.")
                tag = t
            elif mod.name == "rules_d2":
                default_tag = t

    if tag == None:
        tag = default_tag
    if tag == None:
        fail("No d2.version(...) tag declared - a D2 version must be requested, e.g. d2.version(version = \"0.11.0\").")

    # An explicit sha256 always wins, per platform. Otherwise, fall back to
    # the generated mirror in private/versions.bzl (see the bazel-rules
    # repo's .github/scripts/mirrors/d2.nu) - but only for the default
    # (GitHub release) URL: that mirror's checksums are for D2's own release
    # archives specifically, so they'd be meaningless for a version fetched
    # from a `url_template` override.
    defaults = {} if tag.url_template else D2_VERSIONS.get(tag.version, {})
    sha256 = dict(tag.sha256)
    for platform, digest in defaults.items():
        if platform not in sha256:
            sha256[platform] = digest

    _d2_repo(name = "d2", version = tag.version)

    for platform in _PLATFORMS:
        _d2_platform_repo(
            name = _platform_repo_name(platform),
            platform = platform,
            version = tag.version,
            sha256 = sha256,
            url_template = tag.url_template,
        )

_version_tag = tag_class(
    doc = """Requests the D2 version to fetch and register as a toolchain.

    Fetched from D2's GitHub releases by default (`d2lang/d2`, tag `v<version>`)
    - `url_template` overrides this (a string with literal
    '{version}'/'{platform}'/'{asset}' placeholders, `platform` e.g.
    'linux_amd64', `asset` D2's own release filename, e.g.
    'd2-v0.11.0-linux-amd64.tar.gz', substituted via Python-style `.format()`).
    The archive must have the same layout as D2's own. Only takes effect from
    the root module, and only once - declaring it more than once is a build
    error, and one from any other module is ignored. If the root module declares
    none, this module's own default (the newest version in its checksum mirror)
    applies.
    """,
    attrs = {
        "version": attr.string(mandatory = True, doc = "D2 version, e.g. '0.11.0' (without the leading 'v')."),
        "sha256": attr.string_dict(
            doc = "Map of platform (e.g. 'linux_amd64') to the release archive's sha256, for supply-chain integrity. Optional for any version already in private/versions.bzl (a mirror covering every release from 0.8.2, the first to publish a SHA256SUMS file - see the bazel-rules repo's .github/scripts/mirrors/d2.nu) as long as `url_template` isn't set - otherwise required.",
        ),
        "url_template": attr.string(
            doc = "Override the download URL. Defaults to D2's own GitHub release URL. Setting this disables the private/versions.bzl mirror default for `sha256` (see above), since that mirror is specific to D2's own release archives.",
        ),
    },
)

d2 = module_extension(
    implementation = _d2_ext_impl,
    tag_classes = {"version": _version_tag},
)
