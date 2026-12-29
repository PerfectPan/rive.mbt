# Rive Lab views in Rabbita

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-29
- Issue / PR: none

## Goal

Make [the MoonBit UI](../../app/lab/ui/) the single source for Lab views. The existing toolbar and compiler already use Rabbita, while the document template and browser controllers still build most of the interface. Move the shell, dialogs, samples, scene controls, timeline, inspector, analysis, tool forms and results to Rabbita. Use the selected light table design with a charcoal filmstrip and stage, light controls and amber primary actions.

Keep the existing runtime and tool capabilities, keyboard and motion preferences, public commands, generated paths, SDK preflight and file limits. The project home, standalone controls and offline preview remain independent.

## Rendering and state

Build the stable page structure from Rabbita HTML in the isolated JS module at build time. The [document](../../app/lab/index.html) contains metadata, policy and insertion points. Inject the rendered shell and compiled Tailwind theme before the [builder](../../tools/build-lab.mjs) captures the pristine template shared by the Lab and saved replays. Keep the runtime workspace unchanged.

Render changing regions as bounded Rabbita views. Send presentation data and actions across the host boundary. A visible control belongs to one renderer. Keep the canvas, native file pickers, dialog nodes and editable fields stable across tool changes and playback. Preserve focus and drafts during updates. Use escaped text and attributes for file names, labels and diagnostics. The shared select adapter continues to provide keyboard and positioning behavior.

The browser host keeps file access, downloads, sessions, playback scheduling, Canvas painting, native inputs and asynchronous jobs. Publish a replacement scene only after it draws. Recheck the selected asset, mode and trace before using an artifact. Ignore late results, preserve cancellation and keep independent form values across tabs. Do not rebuild the whole page on a frame or copy binary assets into view state.

## Verification and rollback

Build the Lab, run the Lab and AOT tests and verify the rendered shell and dynamic components. Exercise sample disclosure, recording and seeking, input focus, all four tools, stale results, cancellation and both downloads. Check sticky navigation, reduced motion, small screens and the saved replay under the original offline policy. Run the full repository and CI checks in [the contribution flow](../../CONTRIBUTING.md#contribution-flow).

Ship the UI and host changes together. Revert that change together if the shell or a browser interaction regresses. Saved pages contain their own program and stylesheet and need no migration.
