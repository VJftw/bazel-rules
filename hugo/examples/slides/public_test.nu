# Checks the rendered deck has its four slides, with every diagram and
# reveal.js. The site's files are found via runfiles.nu - which works whether
# or not there's a runfiles tree (Bazel on Windows only makes a manifest by
# default, with one entry for the whole site directory).
use std/assert
use runfiles.nu

def site [path: string]: nothing -> string {
    runfiles rlocation $"_main/slides/public/($path)"
}

def main [] {
    for file in [reveal/reveal.js reveal/theme/white.css diagrams/architecture.svg diagrams/build.svg diagrams/payments.svg] {
        assert ((try { site $file } catch { "" }) | path exists) $"($file) is missing"
    }

    let deck = (open --raw (site talks/intro/index.html))
    assert equal ($deck | split row "<section>" | length) 5 "the deck should have 4 slides"
    for diagram in [architecture build payments] {
        assert str contains $deck $'src="/diagrams/($diagram).svg"'
    }
}
