# Terraform's checksum mirror (terraform/private/versions.bzl): Terraform
# 1.x release checksums, the default `sha256` rules_terraform's extension
# uses for a version that isn't given one.
#
# GPG-verified, with a real `gpg` binary on PATH: scrapes
# releases.hashicorp.com's 1.x release list, and verifies each release's
# SHA256SUMS against HashiCorp's published GPG signature. Its releases are one
# small listing, so it's always read whole. See common.nu.

use scripts/mirrors/common.nu

const HASHICORP_RELEASES_BASE_URL = "https://releases.hashicorp.com"
const HASHICORP_PGP_KEY_URL = "https://www.hashicorp.com/.well-known/pgp-key.txt"

# Imports HashiCorp's published key(s) into `gnupg_home`, returning each one's
# (short) key ID - which its releases' signature files are named after.
def import-hashicorp-keys [gnupg_home: string]: nothing -> list<string> {
    # Fetched fresh each run rather than hardcoded, so a key rotation doesn't
    # silently break this - see https://www.hashicorp.com/trust/security.
    # During a rotation the file can hold the old and new keys together, so
    # every key in it is used.
    let key_bytes = (common fetch $HASHICORP_PGP_KEY_URL)
    let key_ids = ($key_bytes | ^gpg --with-colons --show-keys
        | lines
        | each {|line| $line | split row ":" }
        | where {|fields| $fields.0 == "pub" }
        | each {|fields| $fields.4 | str substring (-8).. }
    )
    if ($key_ids | is-empty) {
        error make {msg: $"Could not extract a key ID from ($HASHICORP_PGP_KEY_URL)"}
    }
    common gpg-import $gnupg_home $key_bytes
    $key_ids
}

# `version`'s {platform: sha256}, from its SHA256SUMS - verified against its
# signature by any of `key_ids` (the first one that's published and
# verifies) - or null if it's unavailable/unverifiable.
def checksums [version: string, key_ids: list<string>, gnupg_home: string]: nothing -> any {
    let base = $"($HASHICORP_RELEASES_BASE_URL)/terraform/($version)/terraform_($version)"
    let sums = (try { common fetch $"($base)_SHA256SUMS" } catch { null })
    if $sums == null {
        print --stderr $"> No SHA256SUMS for ($version), skipping"
        return null
    }
    let verified = ($key_ids | any {|key_id|
        let sig = (try { common fetch $"($base)_SHA256SUMS.($key_id).sig" } catch { null })
        $sig != null and (common gpg-verified $gnupg_home $sums $sig)
    })
    if not $verified {
        print --stderr $"> Could not verify signature for Terraform ($version), skipping"
        return null
    }
    $sums
    | decode utf-8
    | lines
    | where {|line| ($line | str trim) != "" }
    | parse --regex '^(?<sha256>\S+)\s+terraform_[0-9.]+_(?<platform>.+)\.zip$'
    | reduce --fold {} {|row, acc| $acc | upsert $row.platform $row.sha256 }
}

export def mirror []: nothing -> record {
    {
        name: "Terraform"
        file: [terraform private versions.bzl]
        variable: TERRAFORM_VERSIONS
        description: {|ctx| [
            "A mirror of Terraform 1.x release checksums, fetched from"
            "releases.hashicorp.com and GPG-verified against HashiCorp's published"
            $"signature for each release \(key ($ctx.key_ids | str join ', ') -"
            "https://www.hashicorp.com/trust/security). Used by `extensions.bzl` as the"
            "default `sha256` for a `terraform.version(...)` tag that doesn't supply one"
            "for a given platform - an explicit `sha256` on the tag always overrides"
            "this."
        ] }
        setup: {|scratch|
            let gnupg_home = ($scratch | path join gnupg)
            {gnupg_home: $gnupg_home, key_ids: (import-hashicorp-keys $gnupg_home)}
        }
        versions: {|ctx, known|
            # Newest first, matching the page's own listing order.
            common fetch $"($HASHICORP_RELEASES_BASE_URL)/terraform"
            | decode utf-8
            | parse --regex 'href="/terraform/(?<version>[^"]+)/"'
            | get version
            | where {|v| $v =~ '^1\.[0-9]+\.[0-9]+$' }
        }
        checksums: {|ctx, version| checksums $version $ctx.key_ids $ctx.gnupg_home }
    }
}
