// A Movie that a `using` declaration releases at the end of its block, also
// when a check throws.
import { Movie } from "../packages/host/runtime.mjs";

class ScopedMovie extends Movie {
  [Symbol.dispose]() {
    this.dispose();
  }
}

export const opened = (bytes) => new ScopedMovie(bytes);
