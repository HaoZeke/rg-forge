# Usage:
# cd $GITROOT/ci/gha
# nickel export --format yaml workflow.ncl -o ../../.github/workflows/build.yml
let makeBuildStep = fun packageName =>
  {
    name = "Build %{packageName}",
    shell = "bash",
    # One broken recipe must not skip upload of siblings (e.g. c-capnproto).
    "if" = "!cancelled()",
    env = {
      TARGET_PLATFORM = m%"${{ matrix.target }}"%,
      MACOSX_DEPLOYMENT_TARGET = "11.0",
    },
    run = m%"pixi r build-ci %{packageName} $TARGET_PLATFORM"%,
  }
in
let workflow = {
  name = "Build all packages",
  on = {
    push = {
      branches = ["main"],
    },
    workflow_dispatch = null,
    pull_request = {
      branches = ["main"],
    }
  },
  permissions = {
    contents = "read",
  },
  concurrency = {
    group = "${{ github.workflow }}-${{ github.ref }}",
    cancel-in-progress = true,
  },
  jobs = {
    build = {
      strategy = {
        matrix = {
          include = [
            { target = "linux-64", os = "ubuntu-22.04" },
            # { target= "win-64",    os= "windows-latest" },
            { target = "osx-64", os = "macos-15-intel" },
            { target = "osx-arm64", os = "macos-15" },
            { target = "linux-aarch64", os = "ubuntu-22.04-arm" },
          ],
        },
        fail-fast = false,
      },
      # PR validation never receives OIDC credentials; publication runs in a push-only job.
      permissions = {
        contents = "read",
      },
      runs-on = "${{ matrix.os }}",
      steps = [
        { uses = "actions/checkout@11d5960a326750d5838078e36cf38b85af677262", with = { fetch-depth = 1 } },
        { uses = "prefix-dev/setup-pixi@19eac09b398e3d0c747adc7921926a6d802df4da", with = { pixi-version = "v0.46.0", cache = true } },
        { name = "Add .pixi/envs/default to the $PATH", shell = "bash", run = m%"echo "$(pwd)/.pixi/envs/default/bin" >> $GITHUB_PATH"% },
        makeBuildStep "c-capnproto",
        makeBuildStep "c-capnproto-musl-static",
        makeBuildStep "capnp-janet",
        makeBuildStep "capnp-janet-musl-static",
        makeBuildStep "vesin",
        makeBuildStep "ira",
        makeBuildStep "rgconf",
        makeBuildStep "rginstanton",
        makeBuildStep "rgmin",
        makeBuildStep "rgsaddle",
        makeBuildStep "readcon",
        makeBuildStep "eon",
        {
          name = "Record build provenance",
          shell = "bash",
          "if" = "!cancelled()",
          env = {
            TARGET_PLATFORM = m%"${{ matrix.target }}"%,
            GIT_SHA = m%"${{ github.sha }}"%,
          },
          run = m%"set -euo pipefail
mkdir -p "$RUNNER_TEMP/rg-forge-qualified"
prov="$RUNNER_TEMP/rg-forge-qualified/provenance-${TARGET_PLATFORM}.tsv"
{
  printf 'git_sha\t%s\n' "$GIT_SHA"
  printf 'target\t%s\n' "$TARGET_PLATFORM"
  printf 'channel\thttps://prefix.dev/rg-forge\n'
  printf 'pixi_lock_sha256\t%s\n' "$(sha256sum pixi.lock | awk '{print $1}')"
  find "$RUNNER_TEMP/rg-forge-qualified" -type f \( -name '*.conda' -o -name '*.tar.bz2' \) -print0 | sort -z | xargs -0 -r sha256sum
} > "$prov""%,
        },
        {
          name = "Upload qualified packages for trusted publication",
          "if" = "!cancelled() && github.event_name == 'push' && github.ref == 'refs/heads/main'",
          uses = "actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02",
          with = {
            name = "rg-forge-packages-${{ matrix.target }}",
            path = "${{ runner.temp }}/rg-forge-qualified",
            if-no-files-found = "error",
            retention-days = 7,
          },
        },
      ],
    },
    publish = {
      needs = ["build"],
      "if" = "!cancelled() && github.event_name == 'push' && github.ref == 'refs/heads/main'",
      runs-on = "ubuntu-22.04",
      permissions = {
        contents = "read",
        id-token = "write",
      },
      steps = [
        { uses = "actions/checkout@11d5960a326750d5838078e36cf38b85af677262", with = { fetch-depth = 1 } },
        { uses = "prefix-dev/setup-pixi@19eac09b398e3d0c747adc7921926a6d802df4da", with = { pixi-version = "v0.46.0", cache = true } },
        { name = "Add .pixi/envs/default to the $PATH", shell = "bash", run = m%"echo "$(pwd)/.pixi/envs/default/bin" >> $GITHUB_PATH"% },
        {
          name = "Download qualified packages",
          uses = "actions/download-artifact@d3f86a106a0bac45b974a628896c90dbdf5c8093",
          with = {
            pattern = "rg-forge-packages-*",
            path = "${{ runner.temp }}/rg-forge-qualified",
            merge-multiple = true,
          },
        },
        {
          name = "Upload all packages",
          shell = "bash",
          run = m%"ci/gha/publish_packages.sh "$RUNNER_TEMP/rg-forge-qualified" rg-forge "$RUNNER_TEMP/publish-manifest.tsv""%,
        },
        {
          name = "Upload publish manifest",
          "if" = "always()",
          uses = "actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02",
          with = {
            name = "rg-forge-publish-manifest",
            path = "${{ runner.temp }}/publish-manifest.tsv",
            if-no-files-found = "warn",
            retention-days = 14,
          },
        },
      ],
    },
  },
}
in workflow
