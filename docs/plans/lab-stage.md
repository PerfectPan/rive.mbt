# Ship the Rive Lab workspace

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-30
- Issue / PR: none

## 1. Goal and scope

Bring the reviewed local design to the [offline workbench](../../app/lab/app.mjs), saved replays and hosted Lab. Give the artboard and playback controls the primary area, with the current task, inputs, runtime and diagnostics in reach. Keep the standalone preview, showcase and playback semantics unchanged. All existing sample IDs, imports, URLs, CLI flags and download formats stay valid.

## 2. Design

The MoonBit UI continues to own the shell. Keep the drawing surface separate from the translucent control layer. Use a small copy of the built-in scene for ambient color when the selection or controls change. Never read back source pixels, resample an imported file, change pointer coordinates or advance an extra frame for decoration. Use a neutral surround for comparison, local files and reduced transparency. The control indicator follows selection and the export actions appear after compilation. Keep motion interruptible and optional. The narrow layout places the stage and samples before the inspector. Keep the controls legible in both themes, with visible keyboard focus.

## 3. Failure and recovery

Keep presentation optional. A missing decoration context or a reduced-motion preference must leave normal controls usable. Preserve the selected view and trace when an import or compilation fails. Never authorize a new SDK import path or fetch external scripts. Reverting the presentation change restores the previous interface without a data migration.

## 4. Delivery checks

Check the packaged UI, fallback paths, comparison view, replay, inputs, keyboard navigation and export results. Exercise the desktop and phone layouts, both themes, motion preferences, long names and sample changes. Run the repository and full verification checks on the candidate before pushing. Require the Pages workflow to pass and check the hosted Lab and preview against the built revision. Refresh the offline toolkit with the next compiler release.
