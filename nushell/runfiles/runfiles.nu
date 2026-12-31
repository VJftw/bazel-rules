# Runfiles lookup for Nushell scripts run by rules_nushell's launchers (a
# nu_binary/nu_test, or another ruleset's nu_launcher - see //:nu.bzl).
#
# Those launchers export RUNFILES_DIR and/or RUNFILES_MANIFEST_FILE and put
# this module on the include path, so a script can:
#
#     use runfiles.nu
#     open (runfiles rlocation "_main/path/to/data.json")

# Resolves `path` - "<repo>/<path within that repo>", e.g.
# "_main/app/name.txt" for a file in the main repository - to its real path.
export def rlocation [path: string] {
    let dir = ($env.RUNFILES_DIR? | default "")
    if $dir != "" {
        let candidate = ($dir | path join $path)
        if ($candidate | path exists) {
            return $candidate
        }
    }

    let manifest = ($env.RUNFILES_MANIFEST_FILE? | default "")
    if $manifest != "" {
        let entries = (open --raw $manifest | lines | where {|line| $line != "" } | each {|line|
            let key = ($line | split row " " | first)
            {key: $key, value: ($line | str substring (($key | str length) + 1)..)}
        })
        # An exact entry, or else the closest parent directory's - a
        # directory output (e.g. a TreeArtifact) is listed as one entry, not
        # one per file inside it.
        let parts = ($path | split row "/")
        for dropped in 0..<($parts | length) {
            let n = (($parts | length) - $dropped)
            let key = ($parts | first $n | str join "/")
            let hit = ($entries | where key == $key | first 1)
            if ($hit | is-not-empty) {
                let rest = ($parts | skip $n)
                return (if ($rest | is-empty) { $hit.0.value } else { [$hit.0.value ...$rest] | path join })
            }
        }
    }

    error make {msg: $"($path) not found in runfiles \(RUNFILES_DIR: '($dir)', RUNFILES_MANIFEST_FILE: '($manifest)'\)"}
}
