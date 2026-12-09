# Runs d2 for a d2_diagram's build action, only passing its output on if it
# fails.
#
# d2 always reports its success on stderr ("success: successfully compiled
# ..."), which Bazel would otherwise print for every diagram it renders -
# and it has no flag to turn that off. Run via the hermetic nu resolved from
# rules_nushell's toolchain, so the action stays shell-free on every
# platform, including Windows. A non-zero exit code from d2 becomes this
# script's own, failing the action.

def --wrapped main [bin: string, ...args] {
    let result = (^$bin ...$args | complete)
    if $result.exit_code != 0 {
        print --stderr --no-newline $result.stdout $result.stderr
        exit $result.exit_code
    }
}
