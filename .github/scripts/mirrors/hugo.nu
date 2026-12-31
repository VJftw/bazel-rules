# Hugo's checksum mirror (hugo/private/versions.bzl): the default `sha256`
# rules_hugo's extension uses for a version of the "extended" variant that
# isn't given one.
#
# From 0.170.0 the standard build's checksums are kept instead, as there's no
# extended one any more.
#
# Plain HTTPS-fetched from Hugo's own combined `checksums.txt` release asset
# (one file per version, covering every variant/platform - not GPG-verified:
# Hugo doesn't publish a signature for it). Only the "extended" variant's
# entries are kept - the default (and recommended) variant; any other variant
# always needs explicit `hashes`. See common.nu.

use scripts/mirrors/common.nu

# Matches hugo_tool's own platforms - kept in sync by hand.
const OS_ARCH_TO_PLATFORM = {
    linux-amd64: "linux_amd64"
    linux-arm64: "linux_arm64"
    darwin-universal: "darwin_universal"
    windows-amd64: "windows_amd64"
    windows-arm64: "windows_arm64"
}

# The main platforms every release has to have, so one going missing - as
# macOS's extended build did in 0.170.0 - fails the refresh, not a user's build.
const REQUIRED_PLATFORMS = [linux_amd64 linux_arm64 darwin_universal windows_amd64]

# Hugo 0.170.0 removed the extended builds, leaving the standard archives.
def standard-only [version: string]: nothing -> bool {
    let parts = ($version | split row "." | first 2 | into int)
    $parts.0 > 0 or $parts.1 >= 170
}

def checksums [version: string]: nothing -> any {
    let url = $"https://github.com/gohugoio/hugo/releases/download/v($version)/hugo_($version)_checksums.txt"
    let content = (try { common fetch $url | decode utf-8 } catch { null })
    if $content == null {
        print --stderr $"> No checksums.txt for ($version), skipping"
        return null
    }
    let build = (if (standard-only $version) { "" } else { "extended_" })
    let sums = ($content
    | lines
    | where {|line| ($line | str trim) != "" }
    | parse --regex ('^(?<sha256>\S+)\s+hugo_' + $build + '[0-9.]+_(?<os_arch>.+)\.(?:tar\.gz|zip|pkg)\s*$')
    | where {|row| $row.os_arch in $OS_ARCH_TO_PLATFORM }
    | reduce --fold {} {|row, acc| $acc | upsert ($OS_ARCH_TO_PLATFORM | get $row.os_arch) $row.sha256 })
    let missing = ($REQUIRED_PLATFORMS | where {|p| $p not-in ($sums | columns) })
    if (standard-only $version) and ($missing | is-not-empty) {
        error make {msg: $"Hugo ($version) has no checksum for ($missing | str join ', ') - have its asset names changed?"}
    }
    $sums
}

export def mirror []: nothing -> record {
    {
        name: "Hugo"
        file: [hugo private versions.bzl]
        variable: HUGO_VERSIONS
        pins: (common extension-pins hugo hugo.version)
        description: {|ctx| [
            "A mirror of the \"extended\" Hugo release variant's checksums (the standard"
            "build's from 0.170.0, which has no separate one), fetched"
            "from Hugo's own combined `checksums.txt` release asset (plain HTTPS, not"
            "signature-verified - Hugo doesn't publish one). Used by extensions.bzl as"
            "the default `sha256` for a `hugo.version(...)` tag that doesn't supply one"
            "for a given platform, when using the default \"extended\" variant - an"
            "explicit `sha256` on the tag always overrides this."
        ] }
        versions: {|ctx, known|
            common list-new-github-versions gohugoio/hugo $known {|releases|
                $releases
                | where {|r| not $r.prerelease }
                | get tag_name
                | parse --regex '^v(?<version>[0-9]+\.[0-9]+\.[0-9]+)$'
                | get version
            }
        }
        checksums: {|ctx, version| checksums $version }
    }
}
