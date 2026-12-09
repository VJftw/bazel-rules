# D2's checksum mirror (d2/private/versions.bzl): the default `sha256`
# rules_d2's extension uses for a version that isn't given one.
#
# Plain HTTPS-fetched from D2's own combined `SHA256SUMS` release asset, not
# signature-verified - D2 doesn't sign it. (Since 0.10.0, D2 also publishes
# a SLSA provenance attestation, but verifying that means downloading every
# archive it covers.) Bounded to the releases that publish SHA256SUMS - from
# MIN_VERSION on; older ones need an explicit `sha256`. See common.nu.

use scripts/mirrors/common.nu

# The first release with a SHA256SUMS asset.
const MIN_VERSION = [0 8 2]

# D2's own `<os>-<arch>` asset names, to this plugin's `<os>_<arch>`.
const PLATFORMS = {
    linux-amd64: linux_amd64
    linux-arm64: linux_arm64
    macos-amd64: darwin_amd64
    macos-arm64: darwin_arm64
    windows-amd64: windows_amd64
    windows-arm64: windows_arm64
}

# Whether version `parts` (e.g. [0 10 1]) is at least `min`.
def at-least [parts: list<int>, min: list<int>]: nothing -> bool {
    let first_difference = ($parts | zip $min | where {|pair| $pair.0 != $pair.1 } | first 1)
    if ($first_difference | is-empty) { true } else { $first_difference.0.0 > $first_difference.0.1 }
}

def checksums [version: string]: nothing -> any {
    let url = $"https://github.com/d2lang/d2/releases/download/v($version)/SHA256SUMS"
    let sums = try {
        common fetch $url | decode utf-8
    } catch {
        print --stderr $"> No SHA256SUMS for d2 ($version), skipping"
        return null
    }
    let by_asset = (
        $sums
        | lines
        | parse --regex '^(?<sha256>[0-9a-f]{64})\s+\*?(?<asset>\S+)$'
    )
    let shas = ($PLATFORMS | transpose os_arch platform | reduce --fold {} {|row, shas|
        let asset = $"d2-v($version)-($row.os_arch).tar.gz"
        let match = ($by_asset | where asset == $asset)
        if ($match | is-empty) { $shas } else { $shas | insert $row.platform $match.0.sha256 }
    })
    if ($shas | is-empty) { null } else { $shas }
}

export def mirror []: nothing -> record {
    {
        name: "D2"
        file: [d2 private versions.bzl]
        variable: D2_VERSIONS
        pins: (common extension-pins d2 d2.version)
        description: {|ctx| [
            "A mirror of D2 release checksums, fetched plain-HTTPS from D2's own combined"
            $"SHA256SUMS release asset \(published since ($MIN_VERSION | str join '.')) - not signature-verified,"
            "as D2 doesn't sign it. Used by extensions.bzl as the default `sha256` for a"
            "`d2.version(...)` tag that doesn't supply one for a given platform - an"
            "explicit `sha256` on the tag always overrides this."
        ] }
        versions: {|ctx, known|
            common list-new-github-versions d2lang/d2 $known {|releases|
                $releases
                | where {|r| not $r.prerelease }
                | get tag_name
                | parse --regex '^v(?<version>[0-9]+\.[0-9]+\.[0-9]+)$'
                | get version
                | where {|v| at-least ($v | split row "." | into int) $MIN_VERSION }
            }
        }
        checksums: {|ctx, version| checksums $version }
    }
}
