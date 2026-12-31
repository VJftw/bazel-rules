use std/assert
use runfiles.nu

# `use`d relative to this file, rather than to the root of this repository.
use ../lib/greeting.nu
use lib/shout.nu

def main [expected_name: string] {
    assert equal (greeting greet "Bazel") "Hello, Bazel!"
    assert equal (shout greet "Bazel") "HELLO, BAZEL!"

    # `data` files are found via runfiles.nu - which works whether or not
    # there's a runfiles tree (Bazel on Windows only makes a manifest by
    # default).
    assert equal (open (runfiles rlocation _main/app/name.txt) | str trim) $expected_name

    # A file inside a directory the manifest lists as one entry - forced here,
    # as some platforms have a runfiles tree that would hide a broken lookup.
    let dir = (mktemp --directory)
    let manifest = ($dir | path join MANIFEST)
    let app = (runfiles rlocation _main/app/name.txt | path dirname)
    $"_main/dir ($app)\n" | save $manifest
    with-env {RUNFILES_DIR: "", RUNFILES_MANIFEST_FILE: $manifest} {
        assert equal (open (runfiles rlocation _main/dir/name.txt) | str trim) $expected_name
    }
    rm --recursive $dir

    # The pinned toolchain version, not whatever `nu` might be on PATH.
    assert equal (version | get version) "0.118.0"
}
