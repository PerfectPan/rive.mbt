// Build-time poster for the Paper Lake showcase.
//
// The SVG is produced by the MoonBit scene core from the same layer model the
// Canvas view consumes, using the fixed reduced-motion Dawn frame.

import { showcasePosterSvg } from "../../_build/js/release/build/internal/showcase/showcase.js";

export function buildPosterSvg({ width = 1600, height = 900 } = {}) {
  const svg = showcasePosterSvg(Number(width), Number(height), 0);
  if (typeof svg !== "string" || !svg.startsWith("<svg")) {
    throw new Error("showcasePosterSvg returned no SVG poster");
  }
  return svg;
}
