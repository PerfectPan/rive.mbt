// A Movie that a `using` declaration releases at the end of its block, also
// when a check throws.
import { Movie } from "../packages/host/runtime.mjs";

class ScopedMovie extends Movie {
  [Symbol.dispose]() {
    this.dispose();
  }
}

export const opened = (bytes) => new ScopedMovie(bytes);

// Opens a release-scoped Movie on `board`, with no clip and the given state machine.
export function selectedMovie(bytes, board = 0, machine = 0) {
  const movie = opened(bytes);
  movie.select(board, -1, machine);
  return movie;
}

// Same as selectedMovie, after two 16 ms frames.
export function primedMovie(bytes, board = 0) {
  const movie = selectedMovie(bytes, board);
  movie.picture(0.016);
  movie.picture(0.016);
  return movie;
}
