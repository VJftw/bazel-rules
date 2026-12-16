use std/assert
use runfiles.nu

# Checks each d2_diagram in BUILD.bazel rendered what it should. `data` files
# are found via runfiles.nu - which works whether or not there's a runfiles
# tree (Bazel on Windows only makes a manifest by default).
def data [path: string]: nothing -> string {
    runfiles rlocation $"_main/($path)"
}

def main [] {
    let svg = (open --raw (data hello.svg) | decode utf-8)
    assert str contains $svg "<svg"
    assert str contains $svg "Hello"

    assert equal (open --raw (data hello.png) | first 8 | skip 1 | decode utf-8) "PNG\r\n\u{1a}\n"
    assert equal (open --raw (data hello.pdf) | first 5 | decode utf-8) "%PDF-"

    let txt = (open --raw (data hello.txt) | decode utf-8)
    assert str contains $txt "client"
    assert str contains $txt "Hello"

    # The fills come from shared/colors.d2, which is only reachable via
    # shared/classes.d2.
    let architecture = (open --raw (data architecture.svg) | decode utf-8)
    assert str contains $architecture "E3F2FD"
    assert str contains $architecture "FFF3E0"
}
