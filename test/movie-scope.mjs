// A Movie that a `using` declaration releases at the end of its block, also
// when a check throws.
import { Movie } from "../packages/host/runtime.mjs";

class ScopedMovie extends Movie {
  [Symbol.dispose]() {
    this.dispose();
  }
}

// Pass the same arguments as Movie.select, or omit them for an unselected movie.
export function opened(bytes, ...selection) {
  const movie = new ScopedMovie(bytes);
  if (selection.length) {
    try {
      movie.select(...selection);
    } catch (error) {
      // The caller's using declaration has not acquired the resource yet.
      using failed = movie;
      throw error;
    }
  }
  return movie;
}

// The input fixtures settle their first machine over two 16 ms frames.
export function primedMovie(bytes, board = 0) {
  const movie = opened(bytes, board, -1, 0);
  movie.picture(0.016);
  movie.picture(0.016);
  return movie;
}
