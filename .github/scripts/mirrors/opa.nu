# OPA's checksum mirror (opa/private/versions.bzl): the default `sha256`
# rules_opa's extension uses for a version that isn't given one.
#
# Plain HTTPS-fetched, not signature-verified: OPA doesn't publish a GPG
# signature (or a sigstore/cosign one) alongside its per-binary `.sha256`
# files. Bounded to the 1.x line (OPA's pre-1.0 releases used a meaningfully
# different versioning scheme). See common.nu.

use scripts/mirrors/common.nu

const MAJOR = "1"

# Matches opa_tool's own asset names - kept in sync by hand.
const ASSET_NAMES = {
    linux_amd64: "opa_linux_amd64_static"
    linux_arm64: "opa_linux_arm64_static"
    darwin_amd64: "opa_darwin_amd64"
    darwin_arm64: "opa_darwin_arm64"
    windows_amd64: "opa_windows_amd64.exe"
}

def fetch-sha256 [version: string, platform: string]: nothing -> any {
    let asset = ($ASSET_NAMES | get $platform)
    let url = $"https://github.com/open-policy-agent/opa/releases/download/v($version)/($asset).sha256"
    try {
        common fetch $url | decode utf-8 | split words | first
    } catch {
        print --stderr $"> No sha256 for opa ($version) ($platform), skipping"
        null
    }
}

export def mirror []: nothing -> record {
    {
        name: "OPA"
        file: [opa private versions.bzl]
        variable: OPA_VERSIONS
        pins: (common extension-pins opa opa.version)
        description: {|ctx| [
            $"A mirror of OPA ($MAJOR).x release checksums, fetched plain-HTTPS from OPA's"
            "own GitHub release `.sha256` files (not signature-verified - OPA doesn't"
            "publish a signature). Used by extensions.bzl as the default `sha256` for"
            "an `opa.version(...)` tag that doesn't supply one for a given platform -"
            "an explicit `sha256` on the tag always overrides this."
        ] }
        versions: {|ctx, known|
            common list-new-github-versions open-policy-agent/opa $known {|releases|
                $releases
                | where {|r| not $r.prerelease }
                | get tag_name
                | parse --regex ('^v(?<version>' + $MAJOR + '\.[0-9]+\.[0-9]+)$')
                | get version
            }
        }
        checksums: {|ctx, version|
            $ASSET_NAMES | columns | reduce --fold {} {|platform, shas|
                let sha256 = (fetch-sha256 $version $platform)
                if $sha256 == null { $shas } else { $shas | insert $platform $sha256 }
            }
        }
    }
}
