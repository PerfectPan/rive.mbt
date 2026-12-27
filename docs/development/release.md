# Release the MoonBit module

English | [简体中文](release.zh-CN.md)

[PerfectPan/rive](../../rive/README.md) is the Mooncakes module. The [private npm project](../../package.json) builds the CLI and web tools. Users installing the module get MoonBit source, not the browser or Node.js applications.

## Check the candidate

1. Choose the module version in [rive/moon.mod](../../rive/moon.mod). Match the dependency example in the [packaged README](../../rive/README.md) and the [consumer check](../../tools/check-consumer.mjs) to that version and review changes to the generated interfaces. For a major release, describe incompatible changes and migration steps.
2. Run the [required checks](../../CONTRIBUTING.md#required-checks). In a clean checkout of the release commit, inspect the package from the module directory.

```sh
moon -C rive package --list
moon -C rive package
```

Check the printed ZIP path. The archive should contain the module manifest, both READMEs, license and notices. Unpack it into a fresh workspace and run the [module examples](../../rive/README.md) from a separate app. Keep generated previews, local settings and upstream assets out.

## Validate with Mooncakes

Check the active account and [public module list](https://mooncakes.io/user/PerfectPan). Use [MoonBit’s account setup](https://docs.moonbitlang.com/en/stable/toolchain/moon/package-manage-tour.html) if authentication is needed. Registry validation contacts the server but does not create a release.

```sh
moon whoami
moon -C rive publish --dry-run
```

A local ZIP can pass while the registry rejects its major version. On a refusal, stop before publishing. Either validate an agreed supported version as a separate candidate or attach the tested ZIP to a GitHub Release with local workspace instructions. A GitHub download does not make `moon add` work.

## Publish and verify

Only after approval and a successful dry run, run `moon -C rive publish` from the same revision. If the response is lost, check the registry before retrying. Verify the exact published version and use a fresh project outside the source workspace to check installation.

```sh
moon view PerfectPan/rive --versions
moon add PerfectPan/rive
```

Record the tested commit and artifact versions in the [release notes](https://github.com/PerfectPan/rive.mbt/releases). For an offline demo, run `npm run lab` and distribute `index.html` and `_build/lab/` separately from the module, with their license notices. Test the pages offline before uploading.

## Publish the Pages demo

The browser demo is published separately from Mooncakes and GitHub Releases. Run `gh workflow run ci.yml --ref main -f deploy_pages=true` from the repository directory. Deployment happens only when this flag is selected manually on `main` and the full CI check passes. Regular CI and pull requests never deploy.
