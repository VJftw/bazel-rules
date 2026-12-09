# Helm's checksum mirror (k8s/private/helm_versions.bzl): the default
# `sha256` rules_k8s's extension uses for a version that isn't given one.
#
# GPG-verified, with a real `gpg` binary on PATH. Helm doesn't publish a
# plain checksums manifest as a GitHub release asset (only detached `.asc`
# signatures) - the plain per-platform `<archive>.sha256` lives at
# get.helm.sh itself, verified here against the matching
# `<archive>.sha256.asc` detached signature from the GitHub release, using
# Helm's own published `KEYS` file. Bounded to the 3.x line. See common.nu.

use scripts/mirrors/common.nu

const GET_HELM_BASE_URL = "https://get.helm.sh"
const HELM_KEYS_URL = "https://raw.githubusercontent.com/helm/helm/main/KEYS"
const MAJOR = "3"

# Every platform helm publishes a release for - not just the ones helm_tool
# supports, so the mirror stays useful even if that set grows later.
const PLATFORMS = [
    darwin-amd64
    darwin-arm64
    linux-386
    linux-amd64
    linux-arm
    linux-arm64
    linux-loong64
    linux-ppc64le
    linux-riscv64
    linux-s390x
    windows-amd64
    windows-arm64
]

def archive-ext [platform: string]: nothing -> string {
    if ($platform | str starts-with "windows-") { "zip" } else { "tar.gz" }
}

# Fetches + GPG-verifies `version`/`platform`'s sha256. Returns the hex
# digest, or null if unavailable/unverifiable.
def fetch-verified-sha256 [version: string, platform: string, gnupg_home: string]: nothing -> any {
    let archive = $"helm-v($version)-($platform).(archive-ext $platform)"
    let fetched = (try {
        {
            sha256_raw: (common fetch $"($GET_HELM_BASE_URL)/($archive).sha256")
            sig: (common fetch $"https://github.com/helm/helm/releases/download/v($version)/($archive).sha256.asc")
        }
    } catch {
        null
    })
    if $fetched == null {
        print --stderr $"> No sha256/signature for helm ($version) ($platform), skipping"
        return null
    }
    if not (common gpg-verified $gnupg_home $fetched.sha256_raw $fetched.sig) {
        print --stderr $"> Could not verify signature for helm ($version) ($platform), skipping"
        return null
    }
    $fetched.sha256_raw | decode utf-8 | split words | first
}

export def mirror []: nothing -> record {
    {
        name: "Helm"
        file: [k8s private helm_versions.bzl]
        variable: HELM_VERSIONS
        pins: (common extension-pins k8s k8s.helm)
        description: {|ctx| [
            $"A GPG-verified mirror of Helm ($MAJOR).x release checksums, fetched from"
            "get.helm.sh (the plain `<archive>.sha256`) and verified against the"
            "matching GitHub release `<archive>.sha256.asc` detached signature, using"
            "Helm's own published KEYS file (https://github.com/helm/helm/blob/main/KEYS)."
            "Used by extensions.bzl as the default `sha256` for a `k8s.helm(...)` tag"
            "that doesn't supply one for a given platform - an explicit `sha256` on"
            "the tag always overrides this."
        ] }
        setup: {|scratch|
            # Fetched fresh each run rather than hardcoded, so a key rotation
            # or new maintainer doesn't silently break this.
            let gnupg_home = ($scratch | path join gnupg)
            common gpg-import $gnupg_home (common fetch $HELM_KEYS_URL)
            {gnupg_home: $gnupg_home}
        }
        versions: {|ctx, known|
            common list-new-github-versions helm/helm $known {|releases|
                $releases
                | get tag_name
                | parse --regex ('^v(?<version>' + $MAJOR + '\.[0-9]+\.[0-9]+)$')
                | get version
            }
        }
        checksums: {|ctx, version|
            $PLATFORMS | reduce --fold {} {|platform, shas|
                let sha256 = (fetch-verified-sha256 $version $platform $ctx.gnupg_home)
                if $sha256 == null { $shas } else { $shas | insert ($platform | str replace "-" "_") $sha256 }
            }
        }
    }
}
