import assert from "node:assert/strict";
import { assertStrictPixels } from "../layout-fixtures.mjs";
import { compare } from "../reference.mjs";

// The two x stops are to the right of the apex. A uniform scale would
// move all three vertices, including the one in the fixed left strip.
export async function verifySlicedNode(load) {
  const frames = await compare(load("n_slice_triangle.riv"), {
    machine: 0,
    steps: [{ dt: 0, inspect({ movie, picture }) {
      const shape = picture.draws.find(d => d.id === 2);
      const { a, b, c, d, x, y } = shape.transform;
      const points = shape.paths[0].segments.map(([u, v]) => [a * u + c * v + x, b * u + d * v + y]);
      assert.deepEqual(points, [[86.5, 16], [500, 189], [0, 189]]);
      assert.deepEqual(movie.board.warnings, []);
      assert.deepEqual(movie.picture(), picture);
    } }],
  });
  assertStrictPixels("n_slice_triangle", frames);
}
