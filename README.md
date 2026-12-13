# rive.mbt

A MoonBit runtime for interactive Rive files. The reference suite pins a Rive commit so new behavior can be checked against the same inputs on every machine.

## Run the reference tests

Install Node.js 20 or later and Git. From this directory, run

```sh
npm ci --ignore-scripts
npm test
```

The first run checks out the pinned upstream revision outside the repository and verifies the Git tree. Subsequent runs reuse the checkout offline. To reuse your own checkout of the pinned revision, set `RIVE_RUNTIME_DIR` to its root. You can also use the registered submodule.

```sh
git submodule update --init --depth 1 vendor/rive-runtime
```

[The reference tests](test/fixtures.test.mjs) verify the upstream corpus and exercise the official runtime. These checks establish expected behavior independently from the MoonBit implementation.

The repository contains a Git reference to the upstream sources and test assets. Their licenses and artifacts stay with [Rive's runtime](https://github.com/rive-app/rive-runtime).
