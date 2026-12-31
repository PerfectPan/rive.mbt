# Smaller standalone exports from offline Lab

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-31
- Issue / PR: follow-up to [#14](https://github.com/PerfectPan/rive.mbt/issues/14)

## 1. Scope

For a given artboard and mode, an offline [Lab export](../../app/lab/documents.mjs) includes shared playback code that the [CLI](../../tools/compile.mjs) can discard at build time. At 0.1.12, the default Atlas JS module is 34,393 bytes in Lab and 21,327 bytes on the command line. Reduce the unneeded code carried by each Lab download. Keep the accepted input set, rejection messages, the public API and the standalone page behavior unchanged.

## 2. Packaging

Build the small groups of support code with the existing build tools. Choose a group from the compiler's plan or the helper calls the emitter generates. Never use an asset name, a text match inside a user string or a list of fixtures to choose behavior. Keep existing uses of supplied support code working. Keep imports explicit and retain license notices. An exported file must have no external dependency, runtime fallback, evaluation of untrusted strings or embedded source file.

Avoid multiplying build variants for feature combinations. Verify static and animated programs, shared masks, nested rigs, property writes, timelines, blends, callbacks and hit testing. Preserve the difference between viewing a frame and advancing by zero.

## 3. Measurement and delivery

On a fixed Node version, compare actual offline JS and HTML downloads before and after. Measure the raw and gzip sizes of each file, including the two documented independent controls. Also measure the cost to the Lab page itself. Cover all previous successful default controls and every selectable mode of those assets. Verify CLI modules, player observations, pixels, independent instances, disposal, rejection paths and both Lab compilation entry points. Preserve old standalone pages and traces.

Run [the full verification](../development/verification.md), report the observed size change separately from compatibility, and retire this plan when the checks pass. Revert or narrow any grouping that breaks parity or increases the aggregate download size.
