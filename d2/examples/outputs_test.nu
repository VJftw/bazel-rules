use std/assert

# Checks each d2_diagram in BUILD.bazel rendered what it should. `data` files
# are available via runfiles, relative to the working directory.
def main [] {
    let svg = (open --raw hello.svg | decode utf-8)
    assert str contains $svg "<svg"
    assert str contains $svg "Hello"

    assert equal (open --raw hello.png | first 8 | skip 1 | decode utf-8) "PNG\r\n\u{1a}\n"
    assert equal (open --raw hello.pdf | first 5 | decode utf-8) "%PDF-"

    let txt = (open --raw hello.txt | decode utf-8)
    assert str contains $txt "client"
    assert str contains $txt "Hello"

    # The fills come from shared/colors.d2, which is only reachable via
    # shared/classes.d2.
    let architecture = (open --raw architecture.svg | decode utf-8)
    assert str contains $architecture "E3F2FD"
    assert str contains $architecture "FFF3E0"
}
