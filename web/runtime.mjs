import { loadRive, describeRive, selectRive, frameRive, pointerRive, inputRive } from "../_build/js/release/build/bridge/bridge.js";

function decodeResult(text) {
  const result = JSON.parse(text);
  if (result.error) throw Error(result.error);
  return result;
}

export class Movie {
  #handle;
  constructor(bytes) {
    if (!(bytes instanceof Uint8Array) || bytes.byteLength > 8388608) throw Error("请选择 8 MiB 以内的 .riv 文件");
    this.#handle = loadRive(bytes);
    this.info = decodeResult(describeRive(this.#handle));
  }
  select(board = 0, clip = -1, machine = -1) {
    const error = selectRive(this.#handle, board, clip, machine);
    if (error) throw Error(error);
    this.board = this.info.boards[board];
    this.machine = this.board.machines[machine];
  }
  picture(seconds = 0, seek = false) {
    return decodeResult(frameRive(this.#handle, seconds, seek));
  }
  pointer(target,event) { return !!pointerRive(this.#handle,target,event); }
  input(index, value) {
    const error = inputRive(this.#handle, index, value);
    if (error) throw Error(error);
  }
}
