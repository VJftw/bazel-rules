"""Analysis test that a `terraform_root`'s `version` doesn't reach what it's given to use.

`version` is set as a build setting, which everything below a target normally
inherits - so e.g. a binary in `srcs` would be built again for every Terraform
version, separately from how the rest of the build builds it.
"""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@rules_terraform//:defs.bzl", "TerraformLocalProviderInfo", "TerraformModuleInfo")

def _version_probe_impl(ctx):
    version = ctx.attr._version[BuildSettingInfo].value
    out = ctx.actions.declare_file("{}/providers/{}_version_{}".format(ctx.label.name, ctx.label.name, version or "unset"))
    ctx.actions.write(out, "")
    return [
        DefaultInfo(files = depset([out])),
        TerraformLocalProviderInfo(files = depset([out])),
    ]

version_probe = rule(
    implementation = _version_probe_impl,
    doc = "Outputs a file named after the Terraform version this target is configured with. Also passes for a local provider.",
    attrs = {"_version": attr.label(default = "@rules_terraform//:version")},
)

def _inputs_configuration_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)
    files = depset(transitive = [
        target[TerraformModuleInfo].transitive_srcs,
        target[DefaultInfo].default_runfiles.files,
    ]).to_list()
    probes = sorted([f.basename for f in files if "_version_" in f.basename])
    asserts.equals(env, [
        "env_label_probe_version_unset",
        "provider_probe_version_unset",
        "src_probe_version_unset",
    ], probes)
    return analysistest.end(env)

inputs_configuration_test = analysistest.make(_inputs_configuration_test_impl)
