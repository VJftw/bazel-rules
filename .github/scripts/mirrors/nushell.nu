# Nushell's checksum mirror (nushell/private/versions.bzl): the default
# `sha256` rules_nushell's extension uses for a version that isn't given one.
#
# Plain HTTPS-fetched from Nushell's own combined `SHA256SUMS` release asset
# (one file per version, covering every platform - not GPG-verified: Nushell
# doesn't publish a signature for it). See common.nu.

use scripts/mirrors/common.nu

# Matches nushell_tool's own triples (plus Windows, which Please doesn't run
# on, for completeness) - kept in sync by hand.
const TRIPLES = {
    linux_amd64: "x86_64-unknown-linux-musl"
    linux_arm64: "aarch64-unknown-linux-musl"
    darwin_amd64: "x86_64-apple-darwin"
    darwin_arm64: "aarch64-apple-darwin"
    windows_amd64: "x86_64-pc-windows-msvc"
    windows_arm64: "aarch64-pc-windows-msvc"
}

def asset-name [version: string, platform: string]: nothing -> string {
    let ext = if ($platform | str starts-with "windows_") { "zip" } else { "tar.gz" }
    $"nu-($version)-($TRIPLES | get $platform).($ext)"
}

def checksums [version: string]: nothing -> any {
    let url = $"https://github.com/nushell/nushell/releases/download/($version)/SHA256SUMS"
    let content = (try { common fetch $url | decode utf-8 } catch { null })
    if $content == null {
        print --stderr $"> No SHA256SUMS for nushell ($version), skipping"
        return null
    }
    let sums = ($content
        | lines
        | parse --regex '^(?<digest>[0-9a-f]{64})\s+\*?(?<name>\S+)$'
        | reduce --fold {} {|row, acc| $acc | insert $row.name $row.digest })
    $TRIPLES | columns | reduce --fold {} {|platform, shas|
        let digest = ($sums | get --optional (asset-name $version $platform))
        if $digest == null { $shas } else { $shas | insert $platform $digest }
    }
}

export def mirror []: nothing -> record {
    {
        name: "Nushell"
        file: [nushell private versions.bzl]
        variable: NUSHELL_VERSIONS
        pins: (
            common extension-pins nushell nushell.version
            | append [
                # rules_nushell's own request, which applies unless the root
                # module makes one.
                {file: [nushell MODULE.bazel], pattern: '(\nnushell\.version\(version = ")([^"]+)("\))'}
                # The example's test checks it runs the version it requests.
                {file: [nushell examples app hello_test.nu], pattern: '(assert equal \(version \| get version\) ")([^"]+)(")'}
            ]
        )
        description: {|ctx| [
            "A mirror of Nushell release checksums, fetched plain-HTTPS from Nushell's"
            "own GitHub release `SHA256SUMS` files (not signature-verified - Nushell"
            "doesn't publish a signature). Used by extensions.bzl as the default"
            "`sha256` for a `nushell.version(...)` tag that doesn't supply one for a"
            "given platform - an explicit `sha256` on the tag always overrides this."
        ] }
        versions: {|ctx, known|
            common list-new-github-versions nushell/nushell $known {|releases|
                $releases
                | where {|r| not $r.prerelease and not $r.draft and ($r.tag_name =~ '^[0-9]+\.[0-9]+\.[0-9]+$') }
                | get tag_name
            }
        }
        checksums: {|ctx, version| checksums $version }
    }
}
