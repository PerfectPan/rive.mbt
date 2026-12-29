# Rive Lab tool workbench

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-29
- Issue / PR: none

## Goal

A developer should be able to open the default sample, compile it and save a working standalone control without changing runtimes. Give compilation, version comparison, coverage and reproduction a persistent place alongside the scene. Keep the checkout example explicitly separate from current-asset operations.

## Boundaries and tradeoffs

Build a Lab-only Rabbita UI with the MoonBit JS backend. Keep it outside the published runtime and its offline multi-target checks. Use Tailwind at build time and embed the generated CSS and bundled program in the existing clean template. Preserve the CSP, SDK preflight, artifact locations, trace schema, CLI, preview and standalone control independence.

Let typed UI state own task selection and presentation. Keep playback, asynchronous work and artifact validity in the existing host and session code. Pass observations and user actions across that boundary. Keep canvas, file inputs and complex tool forms stable across renders. Avoid re-rendering the application on each frame. A CSS-only change would leave navigation and state changes spread across DOM mutations. Moving the runtime and SDK into the framework would couple playback to the UI lifecycle.

### Integration

- Build [the UI module](../../app/lab/ui/moon.mod) directly with the JS target. The root workspace stays unchanged. Pin Rabbita and the build-time Tailwind dependencies. The root npm project remains the only npm project.
- Mount Rabbita on the task header and compiler panel. The host owns other forms, the canvas and file inputs outside both render trees. Switch tools without recreating the scene or replacing form values.
- [The workbench](../../app/lab/workbench.mjs) accepts task selection, compile and download actions. It publishes presentation data without passing module source into the UI. Recheck the current asset and mode before each download. Use the same compiled source for the module and the standalone HTML.
- [The Lab builder](../../tools/build-lab.mjs) generates the default Aurora sample, embeds compiled CSS in the pristine shell and bundles the UI with the program. Check both the original and saved page under the existing CSP.

## Failure and recovery

Never download automatically. Reject stale results after source or mode changes. Retain the current scene on failure and expose a supported sample. Preserve the trace when reselecting the same sample. Provide an exit before discarding work. Label instantaneous actions separately from zero-time advances.

## Delivery and checks

1. Build the isolated UI and stylesheet, verify the default compile and both downloads.
2. Integrate other tools, replay and responsive controls. Verify keyboard navigation, clear/restore, switching, comparison scope, stale output and unsupported input.
3. Run Lab tests, documentation checks, repository checks and full verification. Inspect desktop and phone views, offline reproduction and exported HTML. Keep the existing build entry point so the change can be reverted together.
