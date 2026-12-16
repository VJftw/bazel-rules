# Template for a `hugo_site`'s `<name>_hugo` (`bazel run`) entry point.
#
# Expanded (via `ctx.actions.expand_template`, substituting the `%{...}%`
# tokens below) into a real, per-target script by `private/hugo_preview.bzl`,
# and run by that target's own executable, a nu_launcher (see
# `@rules_nushell//:nu.bzl`) with the hermetic, toolchain-resolved nu.
#
# Stages the site in a temporary directory, then runs hugo against it with
# every argument given to `bazel run` - e.g. `server` for a live-reloading
# preview. Hugo skips symlinked files, but follows symlinked directories, so:
#
# - Each of the site's own top-level directories (and its config) is
#   symlinked to the workspace, so editing them live-reloads and `hugo new`
#   writes to the real files. (On Windows, a directory is a junction instead,
#   which needs no special privileges - and the config is copied.)
# - Other rules' outputs (e.g. rendered diagrams, or a downloaded library's
#   directory) are copied in, dereferencing any symlinks.
# - A top-level directory holding any of those outputs is copied as a whole
#   instead, so its source files don't live-reload. Changed outputs need the
#   runner run again (which rebuilds them).

use runfiles.nu

const HUGO_RLOCATION = "%{hugo_rlocation}%"
const MANIFEST_RLOCATION = "%{manifest_rlocation}%"
# The site's directory (the config's), relative to the workspace root.
const SITE = "%{site}%"
const LABEL = "%{label}%"

# The top-level entry of the site that a workspace-relative path is in, or
# null if it's outside the site.
def component [path: string]: nothing -> any {
    let rest = if $SITE == "" {
        $path
    } else if ($path | str starts-with $"($SITE)/") {
        $path | str substring ($SITE | str length | $in + 1)..
    } else {
        return null
    }
    $rest | split row "/" | first
}

# Copies `src` to `dest`, dereferencing symlinks - a directory file by file,
# since a recursive `cp` would keep any symlinks inside it.
def copy [src: string, dest: string] {
    # Runfiles are symlinks - resolve them to tell a directory from a file.
    if ($src | path expand | path type) == "dir" {
        let src = ($src | path expand --no-symlink)
        mkdir $dest
        for file in (glob --no-dir --follow-symlinks ($src | path join "**" "*")) {
            let target = ($dest | path join ($file | path relative-to $src))
            mkdir ($target | path dirname)
            cp --preserve [] $file $target
        }
    } else {
        mkdir ($dest | path dirname)
        cp --preserve [] $src $dest
    }
}

def is-windows []: nothing -> bool {
    $nu.os-info.name == "windows"
}

# Makes `link` point to `target` - see the header.
def link [target: string, link: string] {
    if not (is-windows) {
        ^ln -s $target $link
    } else if ($target | path type) == "dir" {
        ^cmd /c mklink /J ($link | str replace --all "/" '\') ($target | str replace --all "/" '\') | ignore
    } else {
        copy $target $link
    }
}

def --wrapped main [...args] {
    let workspace = ($env.BUILD_WORKSPACE_DIRECTORY? | default "")
    if $workspace == "" {
        error make {msg: "Run this with `bazel run`, which sets BUILD_WORKSPACE_DIRECTORY."}
    }
    let entries = (open (runfiles rlocation $MANIFEST_RLOCATION))
    let hugo = (runfiles rlocation $HUGO_RLOCATION)

    # A stable directory per workspace and target, replaced on every run.
    let key = ($"($workspace)//($LABEL)" | hash md5 | str substring 0..<12)
    let tmp = if (is-windows) { $env.TEMP } else { $env.TMPDIR? | default "/tmp" }
    let stage = ($tmp | path join $"bazel-hugo-preview-($key)")
    rm --recursive --force $stage
    mkdir ($stage | path join $SITE)

    let generated = ($entries | where not source | each {|e| component $e.stage } | compact | uniq)
    for entry in $entries {
        let c = (component $entry.stage)
        if $entry.source and $c != null and $c not-in $generated {
            let link = ($stage | path join $SITE $c)
            if not ($link | path exists --no-symlink) {
                link ($workspace | path join $SITE $c) $link
            }
        } else {
            let src = if $entry.source {
                $workspace | path join $entry.stage
            } else {
                runfiles rlocation $entry.rlocation
            }
            copy $src ($stage | path join $entry.stage)
        }
    }

    # Before the arguments, so one of the user's own can override it.
    exec $hugo --source ($stage | path join $SITE) ...$args
}
