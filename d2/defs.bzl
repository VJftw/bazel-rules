"""Public API: `d2_diagram` (renders a `.d2` source into a diagram),
`d2_library` (a reusable, transitively-composable set of D2 files to import)
and `d2_fmt_test` (checks files are formatted as `d2 fmt` would, as a real
`bazel test`).

The actual rule implementations live under `private/` - this file just wires
up the public names.
"""

load("//:private/diagram.bzl", _d2_diagram = "d2_diagram")
load("//:private/fmt_test.bzl", _d2_fmt_test = "d2_fmt_test")
load("//:private/library.bzl", _D2LibraryInfo = "D2LibraryInfo", _d2_library = "d2_library")

D2LibraryInfo = _D2LibraryInfo
d2_diagram = _d2_diagram
d2_fmt_test = _d2_fmt_test
d2_library = _d2_library
