// Parses one MoonBit frame into linear-space renderer state.
import { normalize } from "./math.mjs";

const toLinear = (c) => (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
const rgb = (v) => [toLinear(v[0]), toLinear(v[1]), toLinear(v[2])];

export function parseFrame(raw) {
  const f = typeof raw === "string" ? JSON.parse(raw) : raw;
  if (!f || !f.camera || !f.light || !f.water || !f.boat || !f.sun || !f.palette ||
      !f.mist || !f.stars || !f.effects || !Array.isArray(f.fireflies) ||
      !Array.isArray(f.clouds) || !Array.isArray(f.birds)) {
    throw new Error("showcase frame is incomplete");
  }
  const palette = {};
  for (const [key, value] of Object.entries(f.palette)) palette[key] = rgb(value);
  const c = f.camera, l = f.light, w = f.water, b = f.boat, s = f.sun;
  return {
    palette,
    camera: { eye: c.eye, target: c.target, up: c.up, fovDeg: c.fovDeg, near: c.near, far: c.far },
    light: {
      keyDir: normalize(l.keyDir), keyColor: rgb(l.keyColor), keyIntensity: l.keyIntensity,
      ambient: l.ambient, fogColor: rgb(l.fogColor), fogDensity: l.fogDensity,
    },
    water: {
      level: w.level, time: w.time, waveAmp: w.waveAmp, waveSpeed: w.waveSpeed,
      choppiness: w.choppiness, reflection: w.reflection,
      deep: rgb(w.deep), shallow: rgb(w.shallow), glitter: rgb(w.glitter), windDir: w.windDir,
    },
    boat: {
      x: b.x, y: b.y, z: b.z, roll: b.roll, pitch: b.pitch, yaw: b.yaw, sail: b.sail,
      lantern: b.lantern, lanternColor: rgb(b.lanternColor), lanternIntensity: b.lanternIntensity,
    },
    sun: {
      x: s.x, y: s.y, z: s.z, radius: s.radius, intensity: s.intensity,
      color: rgb(s.color), haloColor: rgb(s.haloColor),
    },
    fireflies: f.fireflies,
    clouds: f.clouds,
    birds: f.birds,
    mist: { density: f.mist.density, color: rgb(f.mist.color) },
    stars: { intensity: f.stars.intensity },
    effects: {
      bloom: f.effects.bloom, exposure: f.effects.exposure, vignette: f.effects.vignette,
      grain: f.effects.grain, saturation: f.effects.saturation,
    },
  };
}
