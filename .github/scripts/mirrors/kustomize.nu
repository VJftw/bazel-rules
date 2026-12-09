# kustomize's checksum mirror (k8s/private/kustomize_versions.bzl): the
# default `sha256` rules_k8s's extension uses for a version that isn't given
# one.
#
# Plain HTTPS-fetched from kustomize's own release `checksums.txt` - not
# GPG-verified, as kustomize doesn't publish a signature for it. Bounded to
# the 5.x line - extend `MAJOR` below once kustomize ships a 6.x. See
# common.nu.

use scripts/mirrors/common.nu

const MAJOR = "5"

def checksums [version: string]: nothing -> any {
    let url = $"https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize/v($version)/checksums.txt"
    let content = (try { common fetch $url | decode utf-8 } catch { null })
    if $content == null {
        print --stderr $"> No checksums.txt for ($version), skipping"
        return null
    }
    $content
    | lines
    | where {|line| ($line | str trim) != "" }
    | parse --regex '^(?<sha256>\S+)\s+kustomize_v[0-9.]+_(?<platform>.+)\.(?:tar\.gz|zip)\s*$'
    | reduce --fold {} {|row, acc| $acc | upsert $row.platform $row.sha256 }
}

export def mirror []: nothing -> record {
    {
        name: "kustomize"
        file: [k8s private kustomize_versions.bzl]
        variable: KUSTOMIZE_VERSIONS
        pins: (common extension-pins k8s k8s.kustomize)
        description: {|ctx| [
            $"A mirror of kustomize ($MAJOR).x release checksums, fetched from"
            "kustomize's own GitHub release `checksums.txt` (plain HTTPS, not"
            "GPG-verified - kustomize doesn't publish a signature for it). Used by"
            "extensions.bzl as the default `sha256` for a `k8s.kustomize(...)` tag"
            "that doesn't supply one for a given platform - an explicit `sha256` on"
            "the tag always overrides this."
        ] }
        versions: {|ctx, known|
            common list-new-github-versions kubernetes-sigs/kustomize $known {|releases|
                $releases
                | get tag_name
                | parse --regex ('^kustomize/v(?<version>' + $MAJOR + '\.[0-9]+\.[0-9]+)$')
                | get version
            }
        }
        checksums: {|ctx, version| checksums $version }
    }
}
