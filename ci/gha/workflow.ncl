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
      permissions = {
        id-token = "write",
        contents = "read",
      },
      runs-on = "${{ matrix.os }}",
      steps = [
        { uses = "actions/checkout@v4", with = { fetch-depth = 1 } },
        { uses = "prefix-dev/setup-pixi@v0.8.8", with = { pixi-version = "v0.46.0", cache = true } },
        { name = "Add .pixi/envs/default to the $PATH", shell = "bash", run = m%"echo "$(pwd)/.pixi/envs/default/bin" >> $GITHUB_PATH"% },
        {
          name = "Cache rattler-build built packages for ${{ matrix.target }}",
          uses = "actions/cache@v4",
          with = {
            # Path to platform-specific built packages
            path = "${{ github.workspace }}/output/${{ matrix.target }}",
            key = "${{ runner.os }}-${{ matrix.target }}-rattler-pkgs-${{ github.ref }}-${{ hashFiles('**/recipe.yaml') }}",
            restore-keys = m%"
${{ runner.os }}-${{ matrix.target }}-rattler-pkgs-${{ github.ref }}-
${{ runner.os }}-${{ matrix.target }}-rattler-pkgs-refs/heads/main-
"%,
          }
        },
        makeBuildStep "c-capnproto",
        makeBuildStep "c-capnproto-musl-static",
        makeBuildStep "capnp-janet",
        makeBuildStep "capnp-janet-musl-static",
        makeBuildStep "vesin",
        makeBuildStep "ira",
        makeBuildStep "rgconf",
        makeBuildStep "rginstanton",
        {
          name = "Upload all packages",
          shell = "bash",
          "if" = "!cancelled() && github.event_name == 'push'",
          run = "ci/gha/publish_packages.sh output rg-forge output/publish-manifest.tsv",
        },
      ],
    },
  },
}
in workflow
