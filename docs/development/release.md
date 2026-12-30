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

## Publish the Pages site

The site is published separately from Mooncakes and GitHub Releases. The built directory is `_build/site`. It serves the showcase at `/rive.mbt/`, an unchanged Lab build at `/rive.mbt/lab/` and the offline preview at `/rive.mbt/preview/`. Only explicitly approved Lab outputs are copied into `_build/site`. CI adds the MoonBit core license before upload.

### Build and preview locally

After the [development setup](../../CONTRIBUTING.md#development-setup), run from the repository root:

```sh
npm run site
npm run check:site
python3 -m http.server 8000 --bind 127.0.0.1 --directory _build/site
```

`npm run site` builds the original preview, Rive Lab, the MoonBit showcase scene and the generated site. `npm run check:site` verifies the built directory. Open `http://127.0.0.1:8000/` over HTTP, because ES modules do not load when `_build/site/index.html` is opened directly from disk. Local routes are `/`, `/lab/` and `/preview/`. On GitHub Pages the same relative URLs resolve under `/rive.mbt/`.

### Published contents

`_build/site` contains:

- `index.html`, the showcase page, with the hashed `showcase/app-<hash>.js` entry and its `showcase/chunks/` lazy chunks.
- `lab/`, limited to the approved build outputs: `index.html`, `pulse-replay.html`, `pulse.json`, `pulse.riv`, `sky.html`, `sky.mjs` and `sky.riv`.
- `preview/index.html`, the unchanged offline preview from `index.html`.
- `aot/sky.mjs` and `aot/sky.html`, the compiled standalone control.
- `data/evidence.json`, the comparison, replay and AOT evidence embedded in the page.
- `licenses/LICENSE` and `licenses/THIRD_PARTY_NOTICES.md`. CI adds `licenses/moonbitlang-core/` before upload.

### Rive state and the 3D stage

The live window plays the `sky.riv` sample with the rive.mbt runtime. The page reads the `mode` enum value exposed by the runtime and uses it to drive the independent paper-lake stage. The stage is a MoonBit scene rendered with WebGL2, with a Canvas2D paper-cut fallback and an inline SVG poster. It is not native Rive 3D. The `.riv` supplies animation and state only, while the geometry, camera, lighting and transitions come from `rive/internal/showcase` and the scene host. When reduced motion is active, automatic camera and water motion stop and state changes still update the stage. The offline preview, Lab files and toolkit download remain separate deliverables; this showcase does not embed or rewrite them.

### Smoke-check the site

Run the local server above and check both a desktop browser and a phone-width browser or device:

1. Load `http://127.0.0.1:8000/?lang=en` and confirm the paper-lake stage, the `sky.riv` window, the navigation links and the install section are visible without overlap.
2. Choose `Night` in the Rive state buttons. The `sky.riv` window changes state, the status text reports `Night`, and the independent lake stage follows it.
3. Open `http://127.0.0.1:8000/?lang=en&scene=canvas`. The page states that it is using the 2D paper-cut renderer, and switching `Night` still updates the stage.
4. Scroll to the radio sample and move the frequency slider away from `93.0 MHz`. The readout, pointer and knob update without playing audio.
5. At phone width, open Rive Lab at `/lab/`. Check the featured sample, playback and tools. Open **更多样本**, choose **山湖天色** and select **Night**. Switch to **AOT** and verify that the night scene and recording stay in place.
6. Open the offline preview at `/preview/`. Expand **经典示例** and select **调频电台**. To check **Night** here, use **打开 .riv** to open `_build/lab/sky.riv` from the toolkit and choose **Night** under the semantic actions.

On GitHub Pages, run `gh workflow run ci.yml --ref main -f deploy_pages=true` from the repository directory. Deployment happens only when this flag is selected manually on `main` and the full CI check passes. Regular CI and pull requests never deploy.
