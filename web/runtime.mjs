import {
  currentRive,
  describeRive,
  frameRive,
  inputRive,
  loadRive,
  pointerRive,
  selectRive,
} from "../_build/js/release/build/bridge/bridge.js";

function decodeResult(text) {
  const result = JSON.parse(text);
  if (result.error) throw Error(result.error);
  return result;
}

// A timeline can be reused at different speeds in different states.
export function seekSeconds(track, rate, frame) {
  if (!rate || !track || track.start_frame === track.end_frame) return null;
  const t = Math.min(Math.max(frame, track.start_frame), track.end_frame);
  const distance = rate < 0 ? track.end_frame - t : t - track.start_frame;
  return distance / (track.fps * Math.abs(rate));
}

export class Movie {
  #handle;
  constructor(bytes) {
    if (!(bytes instanceof Uint8Array) || bytes.byteLength > 8388608) {
      throw Error("请选择 8 MiB 以内的 .riv 文件");
    }
    this.#handle = loadRive(bytes);
    this.info = decodeResult(describeRive(this.#handle));
  }
  select(board = 0, clip = -1, machine = -1) {
    const error = selectRive(this.#handle, board, clip, machine);
    if (error) throw Error(error);
    this.board = this.info.boards[board];
    this.machine = this.board.machines[machine];
  }
  picture(seconds, seek = false) {
    if (seconds === undefined) return decodeResult(currentRive(this.#handle));
    return decodeResult(frameRive(this.#handle, seconds, seek));
  }
  pointer(target, event) {
    return !!pointerRive(this.#handle, target, event);
  }
  input(index, value) {
    const error = inputRive(this.#handle, index, value);
    if (error) throw Error(error);
  }
}
