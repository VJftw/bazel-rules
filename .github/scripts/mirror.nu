# Refreshes the modules' checksum mirrors - their generated
# `private/*versions.bzl`, the default `sha256` for the tools they download -
# for every tool, or just the ones named:
#
#   cd .github && bazel run //scripts:mirror
#   cd .github && bazel run //scripts:mirror -- terraform helm
#
# Only releases that aren't mirrored yet are looked up. With `--all`, every
# release is looked up and verified again - e.g. after a tool rotates its
# signing key - and anything that changed is reported:
#
#   cd .github && bazel run //scripts:mirror -- --all terraform
#
# Each tool's implementation is a module in mirrors/, and the driver they
# share is mirrors/common.nu - see it for how to add another.

use scripts/mirrors/common.nu
use scripts/mirrors/d2.nu
use scripts/mirrors/helm.nu
use scripts/mirrors/hugo.nu
use scripts/mirrors/kubectl.nu
use scripts/mirrors/kustomize.nu
use scripts/mirrors/nushell.nu
use scripts/mirrors/opa.nu
use scripts/mirrors/plantuml.nu
use scripts/mirrors/terraform.nu

# Every mirror, by the name it's run as.
def tools []: nothing -> record {
    {
        d2: (d2 mirror)
        helm: (helm mirror)
        hugo: (hugo mirror)
        kubectl: (kubectl mirror)
        kustomize: (kustomize mirror)
        nushell: (nushell mirror)
        opa: (opa mirror)
        plantuml: (plantuml mirror)
        terraform: (terraform mirror)
    }
}

def main [
    ...names: string # the mirrors to refresh (default: all of them)
    --all # look up and verify every release again, not only new ones
] {
    let tools = (tools)
    let unknown = ($names | where {|name| $name not-in ($tools | columns) })
    if ($unknown | is-not-empty) {
        error make {msg: $"No mirror called ($unknown | str join ', ') - there's: ($tools | columns | str join ', ')"}
    }

    # Every mirror is refreshed even if another fails, which is then an error.
    let failed = (if ($names | is-empty) { $tools | columns } else { $names } | each {|name|
        try {
            common refresh $name ($tools | get $name) --all=$all
            null
        } catch {|err|
            print --stderr $"ERROR: ($err.msg)"
            $name
        }
    } | compact)
    if ($failed | is-not-empty) {
        error make {msg: $"Could not refresh: ($failed | str join ', ')"}
    }
}
