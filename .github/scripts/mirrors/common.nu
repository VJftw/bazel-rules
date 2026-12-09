# The checksum mirror driver, and helpers for the tools' implementations in
# this directory - see ../mirror.nu, which runs them.
#
# Each mirror maintains a module's generated `private/*versions.bzl`: a
# `<NAME> = {version: ...}` dict (in buildifier's own style, so it's never
# reformatted), which that module's extension reads the default `sha256`
# from.
#
# A tool's implementation is a module exporting `mirror []`, which returns
# a record describing it - everything that differs between tools:
#
#   name:        what to call the tool in messages, e.g. "Terraform"
#   file:        its generated file, as path components from the repository
#                root, e.g. [terraform private versions.bzl]
#   variable:    the dict's name in that file, e.g. TERRAFORM_VERSIONS
#   description: {|ctx| ...} - the lines describing the mirror in the file's
#                header, after the line saying how it was generated
#   setup:       (optional) {|scratch| ...} - anything needed before looking
#                up versions, e.g. importing signing keys into a keyring in
#                `scratch` (a directory removed afterwards). Its result is
#                the `ctx` the other closures get.
#   versions:    {|ctx, known| ...} - the tool's released versions, newest
#                first. It can stop listing once it reaches versions in
#                `known` (already mirrored) - see list-new-github-versions.
#   checksums:   {|ctx, version| ...} - `version`'s verified checksums: a
#                {platform: sha256} record (or a single sha256, for a tool
#                with one download per version), or null if there are none
#                that could be verified.
#   pins:        (optional) the places that set a version of the tool which
#                is kept at the newest mirrored version - its examples' and
#                README's requests (see `extension-pins`), and rules_nushell's
#                own default: a list of {file: [...path components], pattern:
#                regex}, where `pattern` matches at least once in `file`,
#                with three groups - the text before the version, the
#                version, and the text after it. Every match is updated.
#   newest:      (optional) {|versions| ...} - the newest of the mirrored
#                `versions`, for `pins`. Defaults to `newest-version`.
#
# Everything else - which versions to look up, merging them in, `--all`'s
# report, writing the file and updating the pins - is `refresh`, below.
#
# With $MIRROR_SUMMARY set, `refresh` also appends a Markdown list of what
# it changed (versions newly mirrored, pins moved) to that file - e.g. for
# the nightly workflow's pull request description.
#
# Incremental: versions already in the existing file are carried over as-is,
# never re-fetched or re-verified - only releases published since the last
# refresh are looked up, so a refresh (e.g. the nightly workflow's) is cheap
# when nothing new has shipped. With `--all`, every version is looked up and
# verified again, e.g. after a tool rotates its signing key.

const USER_AGENT = "bazel-rules-mirror-script"

# Releases are only looked up until this many in a row are already mirrored -
# see `list-new-github-versions`.
const STOP_AFTER_MIRRORED = 20

# The root of the repository the script was run from (by `bazel run`, which
# sets BUILD_WORKSPACE_DIRECTORY).
export def repo-root []: nothing -> string {
    let workspace = ($env.BUILD_WORKSPACE_DIRECTORY? | default "")
    if $workspace == "" {
        error make {msg: "BUILD_WORKSPACE_DIRECTORY not set - run this with `bazel run`"}
    }
    ^git -C $workspace rev-parse --show-toplevel | str trim
}

# HTTP headers for downloads.
export def headers []: nothing -> list<string> {
    [User-Agent $USER_AGENT]
}

# Authenticates to the GitHub API with $GITHUB_TOKEN when it's set (e.g. in
# the nightly workflow) - unauthenticated requests are limited to 60 an hour.
export def github-api-headers []: nothing -> list<string> {
    let token = ($env.GITHUB_TOKEN? | default "")
    if $token == "" {
        headers
    } else {
        headers | append [Authorization $"Bearer ($token)"]
    }
}

export def fetch [url: string]: nothing -> binary {
    http get --raw --headers (headers) $url | into binary
}

# The versions released in `repo`'s GitHub releases, newest first, stopping
# once it's past the ones in `known`. `release_versions` turns a page of
# GitHub's release objects into the versions in it that this mirror covers.
#
# GitHub lists releases newest (created) first, so this walks that list until
# it's seen STOP_AFTER_MIRRORED releases in a row that are already known -
# which still catches a release for an older line cut after newer ones (e.g. a
# backported patch), or one whose assets were only uploaded after the last
# refresh, but never pages back through old releases that never had anything
# to mirror. With nothing `known` (e.g. for `--all`), it lists every release.
export def list-new-github-versions [repo: string, known: list<string>, release_versions: closure]: nothing -> list<string> {
    generate {|state|
        if $state.done { return {} }
        let releases = (http get --headers (github-api-headers) $"https://api.github.com/repos/($repo)/releases?per_page=100&page=($state.page)")
        if ($releases | is-empty) { return {} }
        mut run = $state.run
        mut versions = []
        for version in (do $release_versions $releases) {
            $versions = ($versions | append $version)
            if $version in $known {
                $run += 1
                if $run >= $STOP_AFTER_MIRRORED { break }
            } else {
                $run = 0
            }
        }
        {out: $versions, next: {page: ($state.page + 1), run: $run, done: ($run >= $STOP_AFTER_MIRRORED)}}
    } {page: 1, run: 0, done: false}
    | flatten
}

# Imports the armored/binary public keys in `keys` into the GnuPG home
# `gnupg_home`, creating it if needed.
export def gpg-import [gnupg_home: string, keys: binary]: nothing -> nothing {
    mkdir $gnupg_home
    ^chmod 700 $gnupg_home
    with-env {GNUPGHOME: $gnupg_home} {
        $keys | ^gpg --quiet --import
    }
}

# Whether `signature` is a good detached signature of `data` by a key in
# `gnupg_home`.
export def gpg-verified [gnupg_home: string, data: binary, signature: binary]: nothing -> bool {
    let dir = (mktemp --directory)
    let data_path = ($dir | path join data)
    let sig_path = ($dir | path join data.sig)
    # gpg verification is byte-exact, so these are written out unmodified.
    $data | save --raw $data_path
    $signature | save --raw $sig_path
    # In English whatever the invoking user's locale, to match against.
    let result = (with-env {GNUPGHOME: $gnupg_home, LC_ALL: C} {
        ^gpg --verify $sig_path $data_path | complete
    })
    rm --recursive --force $dir
    $result.exit_code == 0 and ($result.stderr | str contains "Good signature")
}

# The versions already mirrored in `file`'s `<name> = {...}`, if it exists.
# (Nushell's `from json` accepts its trailing commas.)
def load-existing [file: string, name: string]: nothing -> record {
    if not ($file | path exists) {
        return {}
    }
    let found = (open --raw $file | parse --regex ('(?s)' + $name + '\s*=\s*(?<dict>\{.*\})\s*$'))
    if ($found | is-empty) {
        error make {msg: $"Could not find ($name) = {...} in existing ($file)"}
    }
    $found.0.dict | from json
}

# `value` (a string, or a record of them, nested) as a Starlark dict literal,
# in buildifier's style: four-space indents and trailing commas.
def to-build-literal [indent: int]: any -> string {
    let value = $in
    if ($value | describe | str starts-with "record") {
        if ($value | is-empty) {
            return "{}"
        }
        let pad = ("" | fill --character " " --width (($indent + 1) * 4))
        let entries = ($value | items {|key, v|
            $"($pad)($key | to json): ($v | to-build-literal ($indent + 1)),"
        })
        let close = ("" | fill --character " " --width ($indent * 4))
        $"{\n($entries | str join "\n")\n($close)}"
    } else {
        $value | to json
    }
}

# Writes `entries` to `file` as `<name> = {...}`, after `header` as the
# file's docstring.
def write-mirror [file: string, name: string, header: list<string>, entries: record]: nothing -> nothing {
    let docstring = ($header | str join "\n")
    $"\"\"\"($docstring)\n\"\"\"\n\n($name) = ($entries | to-build-literal 0)\n" | save --force --raw $file
    print --stderr $"Wrote ($file)"
}

def is-record []: any -> bool {
    $in | describe | str starts-with "record"
}

# `existing` with `fetched`'s entries in place of its own, in the same order
# (so re-verifying them changes nothing else), after any versions that are new
# - newest first, as `versions` lists them.
def merge-entries [existing: record, fetched: record]: nothing -> record {
    let new_only = ($fetched | reject --optional ...($existing | columns))
    let refreshed = ($fetched | reject --optional ...($new_only | columns))
    $new_only | merge ($existing | merge $refreshed)
}

# For `--all`: reports what changed between `existing` and the re-verified
# `fetched`.
def report-reverification [name: string, existing: record, fetched: record]: nothing -> nothing {
    let rechecked = ($existing | columns | where {|v| $v in ($fetched | columns) })
    let changed = ($rechecked | each {|version|
        let old = ($existing | get $version)
        let new = ($fetched | get $version)
        if ($old | is-record) and ($new | is-record) {
            $old | columns | append ($new | columns) | uniq
            | where {|platform| ($old | get --optional $platform) != ($new | get --optional $platform) }
            | each {|platform| {
                version: $version
                what: $"($version) ($platform)"
                mirrored: ($old | get --optional $platform)
                now: ($new | get --optional $platform)
            } }
        } else if $old != $new {
            [{version: $version, what: $version, mirrored: $old, now: $new}]
        } else {
            []
        }
    } | flatten)
    let unverified = ($existing | columns | where {|v| $v not-in ($fetched | columns) })

    let changed_versions = ($changed | get --optional version | default [] | uniq | length)
    print --stderr $"($name): re-verified ($rechecked | length) of ($existing | columns | length) mirrored version\(s\), ($changed_versions) with changed checksums"
    if ($changed | is-not-empty) {
        print --stderr $"WARNING: these already-mirrored ($name) releases' checksums changed - the new ones verified, but check why before committing:"
        for change in $changed {
            print --stderr $"  ($change.what): ($change.mirrored | default '(none)') -> ($change.now | default '(none)')"
        }
    }
    if ($unverified | is-not-empty) {
        print --stderr $"WARNING: could not re-verify these ($name) versions, so kept them as they were: ($unverified | str join ', ')"
    }
}

# Refreshes `tool`'s mirror (see the top of this file), named `key` - e.g.
# `bazel run //scripts:mirror -- <key>`.
export def refresh [
    key: string
    tool: record
    --all # look up and verify every version again, not only new ones
]: nothing -> nothing {
    let file = ([(repo-root)] | append $tool.file | path join)
    let existing = (load-existing $file $tool.variable)
    let mirrored = ($existing | columns)
    print --stderr $"($tool.name): ($mirrored | length) versions already mirrored"

    let scratch = (mktemp --directory)
    let result = (try {
        let ctx = if $tool.setup? == null { {} } else { do $tool.setup $scratch }

        let listed = (do $tool.versions $ctx (if $all { [] } else { $mirrored }))
        let versions = if $all {
            # Including any mirrored version that's no longer listed.
            $listed | append ($mirrored | where {|v| $v not-in $listed })
        } else {
            $listed | where {|v| $v not-in $mirrored }
        }
        if $all {
            print --stderr $"($tool.name): re-verifying all ($versions | length) release\(s\)"
        } else {
            print --stderr $"($tool.name): found ($versions | length) release\(s\) not mirrored yet"
        }

        let fetched = ($versions | reduce --fold {} {|version, acc|
            print --stderr $"Processing ($tool.name) ($version)..."
            let sums = (do $tool.checksums $ctx $version)
            if $sums == null or (($sums | is-record) and ($sums | is-empty)) {
                $acc
            } else {
                $acc | insert $version $sums
            }
        })
        {ok: {ctx: $ctx, fetched: $fetched}}
    } catch {|err|
        {error: $err}
    })
    rm --recursive --force $scratch
    if $result.error? != null {
        error make {msg: $"($tool.name): ($result.error.msg)"}
    }

    if $all {
        report-reverification $tool.name $existing $result.ok.fetched
    }
    let header = [
        $"GENERATED by `cd .github && bazel run //scripts:mirror -- ($key)` - see"
        $".github/scripts/mirrors/($key).nu."
        ""
    ] | append (do $tool.description $result.ok.ctx)
    let entries = (merge-entries $existing $result.ok.fetched)
    write-mirror $file $tool.variable $header $entries

    let added = ($result.ok.fetched | columns | where {|v| $v not-in $mirrored })
    mut summary = if ($added | is-empty) { [] } else { [$"- ($tool.name): mirrored ($added | str join ', ')"] }

    let pins = ($tool.pins? | default [])
    if not ($pins | is-empty) and not ($entries | is-empty) {
        let versions = ($entries | columns)
        let newest = if $tool.newest? == null { newest-version $versions } else { do $tool.newest $versions }
        for pin in $pins {
            let moved = (set-pin $tool.name $pin $newest)
            if $moved != null {
                $summary = ($summary | append $moved)
            }
        }
    }

    let summary_file = ($env.MIRROR_SUMMARY? | default "")
    if $summary_file != "" and not ($summary | is-empty) {
        ($summary | str join "\n") + "\n" | save --append --raw $summary_file
    }
}

# Pins for the version a module requests with `tag` - e.g.
# `extension-pins opa opa.version` for every `opa.version(version = "...")`
# in opa/MODULE.bazel (the module's own default, which applies unless the
# root module requests one), opa/examples/MODULE.bazel and opa/README.md.
export def extension-pins [module: string, tag: string]: nothing -> list<record> {
    let pattern = ('(' + ($tag | str replace --all '.' '\.') + '\(\s*version = ")([^"]+)(")')
    [
        {file: [$module MODULE.bazel], pattern: $pattern}
        {file: [$module examples MODULE.bazel], pattern: $pattern}
        {file: [$module README.md], pattern: $pattern}
    ]
}

# The highest of `versions`, comparing their dot-separated parts as numbers.
export def newest-version [versions: list<string>]: nothing -> string {
    $versions
    | sort-by {|version|
        $version | split row "." | each {|part|
            let digits = ($part | parse --regex '^(?<n>[0-9]+)' | get --optional 0.n | default "0")
            $digits | fill --alignment right --character "0" --width 12
        } | str join "."
    }
    | last
}

# Sets every version `pin` (see the top of this file) matches to `version` -
# returning a line saying what it moved, or null if it was already there.
def set-pin [name: string, pin: record, version: string]: nothing -> any {
    let relative = ($pin.file | path join)
    let file = ([(repo-root)] | append $pin.file | path join)
    let content = (open --raw $file)
    let current = ($content | parse --regex $pin.pattern | each {|m| $m | values | get 1 } | uniq)
    if ($current | is-empty) {
        error make {msg: $"($name): expected its version pin's pattern to match in ($file)"}
    }
    if $current == [$version] {
        return null
    }
    $content | str replace --all --regex $pin.pattern ("${1}" + $version + "${3}") | save --force --raw $file
    print --stderr $"($name): ($current | str join ', ') -> ($version), in ($relative)"
    $"- ($name): ($current | str join ', ') → ($version) in `($relative)`"
}
