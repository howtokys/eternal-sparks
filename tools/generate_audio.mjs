// Run from the project root with node tools/generate_audio.mjs.
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";

const rate = 22050;
const tau = 2 * Math.PI;
let noise = 7321;

function randomSample() {
  noise = (Math.imul(noise, 1664525) + 1013904223) >>> 0;
  return noise / 2147483648 - 1;
}

function buffer(seconds) {
  const frames = Math.ceil(seconds * rate);
  return [new Float32Array(frames), new Float32Array(frames)];
}

function layer(out, start, seconds, pan, sample) {
  const first = Math.round(start * rate);
  const left = Math.sqrt((1 - pan) / 2);
  const right = Math.sqrt((1 + pan) / 2);
  for (let i = 0; i < seconds * rate; i++) {
    const index = (first + i) % out[0].length;
    const value = sample(i / rate, i / (seconds * rate));
    out[0][index] += value * left;
    out[1][index] += value * right;
  }
}

function write(path, samples, peak, mono = false) {
  const channels = mono ? 1 : 2;
  const size = samples[0].length * channels * 2;
  const wav = Buffer.alloc(44 + size);
  wav.write("RIFF", 0);
  wav.writeUInt32LE(36 + size, 4);
  wav.write("WAVEfmt ", 8);
  wav.writeUInt32LE(16, 16);
  wav.writeUInt16LE(1, 20);
  wav.writeUInt16LE(channels, 22);
  wav.writeUInt32LE(rate, 24);
  wav.writeUInt32LE(rate * channels * 2, 28);
  wav.writeUInt16LE(channels * 2, 32);
  wav.writeUInt16LE(16, 34);
  wav.write("data", 36);
  wav.writeUInt32LE(size, 40);
  let max = 0;
  for (const track of samples) for (const value of track) max = Math.max(max, Math.abs(value));
  const gain = max ? peak / max : 1;
  for (let i = 0; i < samples[0].length; i++) {
    for (let channel = 0; channel < channels; channel++) {
      wav.writeInt16LE(Math.round(samples[channel][i] * gain * 32767), 44 + (i * channels + channel) * 2);
    }
  }
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, wav);
}

const triangle = (phase) => (2 / Math.PI) * Math.asin(Math.sin(phase));

function note(out, start, length, midi, amount, pan, voice) {
  const hz = 440 * 2 ** ((midi - 69) / 12);
  layer(out, start, length, pan, (time, progress) => {
    const phase = tau * hz * time;
    const rise = Math.min(1, time / (voice === "veil" ? 0.18 : 0.014));
    const release = Math.min(1, (1 - progress) * 9);
    if (voice === "veil") {
      return amount * rise * release * (Math.sin(phase) + 0.25 * Math.sin(phase * 1.003 * 2)) / 1.25;
    }
    if (voice === "glass") {
      return amount * rise * release * Math.exp(-progress * 4) *
        (Math.sin(phase) + 0.37 * Math.sin(phase * 2.007) * Math.exp(-progress * 4));
    }
    const waveform = voice === "pulse" ?
      0.74 * triangle(phase) + 0.26 * Math.sin(phase * 3) : triangle(phase);
    return amount * rise * release * Math.exp(-progress * 2.6) * waveform;
  });
}

function sweep(out, start, length, from, to, gain, grit = 0, edge = 0.012, bowed = false) {
  let filtered = 0;
  layer(out, start, length, 0, (time, progress) => {
    filtered += (randomSample() - filtered) * 0.32;
    const phase = tau * (from * time + (to - from) * time * progress / 2);
    const envelope = Math.min(1, time / edge) * (1 - progress) ** (bowed ? 0.85 : 2.4);
    return gain * envelope * (Math.sin(phase) * (1 - grit) +
      grit * filtered + Math.sin(phase * 2.51) * grit * 0.32);
  });
}

// Each score uses an eight-bar arrangement. Delays wrap into the next loop.
const scores = [
  { name: "portal_at_rest", bpm: 78, keys: [45, 41, 48, 43, 45, 41, 50, 43],
    line: [12, 19, 15, 22, 19, 15, 14, 12], voice: "glass", drive: 0.12, mode: "minor" },
  { name: "forest", bpm: 94, keys: [50, 50, 53, 48, 50, 55, 53, 48],
    line: [12, 15, 19, 17, 15, 10, 12, 7], voice: "wood", drive: 0.32, mode: "minor" },
  { name: "ice", bpm: 82, keys: [54, 50, 57, 52, 54, 50, 52, 49],
    line: [24, 19, 22, 15, 26, 19, 17, 14], voice: "glass", drive: 0.13, mode: "minor" },
  { name: "frozen_ruins", bpm: 108, keys: [47, 47, 48, 45, 47, 50, 48, 46],
    line: [12, 13, 19, 15, 10, 12, 18, 13], voice: "pulse", drive: 0.43, mode: "dark" },
  { name: "dark_knight", bpm: 132, keys: [45, 45, 41, 43, 45, 48, 41, 44],
    line: [12, 19, 15, 13, 12, 15, 17, 22], voice: "pulse", drive: 0.65, mode: "minor" },
  { name: "goblin_giant", bpm: 120, keys: [43, 43, 48, 41, 43, 46, 48, 42],
    line: [12, 12, 15, 10, 10, 17, 15, 13], voice: "wood", drive: 0.8, mode: "dark" },
  { name: "zombie_man", bpm: 145, keys: [42, 42, 43, 40, 42, 45, 43, 41],
    line: [12, 13, 18, 12, 15, 13, 22, 18], voice: "glass", drive: 0.62, mode: "dark" },
];

for (const score of scores) {
  const beat = 60 / score.bpm;
  const out = buffer(32 * beat);
  for (let bar = 0; bar < 8; bar++) {
    const start = bar * 4 * beat;
    const key = score.keys[bar];
    const third = score.mode === "dark" && bar % 2 ? 1 : 3;
    for (const [index, interval] of [0, third, 7, 12].entries()) {
      note(out, start + index * 0.04, beat * 3.85, key + interval + 12, 0.12,
        (index - 1.5) * 0.37, "veil");
    }
    const steps = score.drive > 0.55 ? [0, 0.75, 1.5, 2, 2.75, 3.5] : [0, 1.5, 2.5];
    for (const [i, step] of steps.entries()) {
      const octave = i % 3 === 2 ? 7 : 0;
      note(out, start + beat * step, beat * 0.68, key - 12 + octave, 0.35, 0, "wood");
    }
    for (const [i, step] of [0.5, 1.25, 2, 3, 3.5].entries()) {
      if (score.drive < 0.2 && i % 2 && bar % 2 === 0) continue;
      const pitch = key + score.line[(i + bar * 2) % score.line.length];
      note(out, start + beat * step, beat * (score.voice === "glass" ? 1.3 : 0.65),
        pitch, 0.23, i % 2 ? 0.4 : -0.36, score.voice);
      note(out, start + beat * (step + 0.75), beat * 0.7, pitch, 0.058, i % 2 ? -0.58 : 0.58, score.voice);
    }
    for (const step of [0, 2.0, ...(score.drive > 0.55 ? [2.75, 3.5] : [])]) {
      sweep(out, start + beat * step, 0.2, 107, 41, score.drive * 0.62, 0.12);
    }
    for (const step of [1, 3]) {
      sweep(out, start + beat * step, 0.105, 360, 170, score.drive * 0.4, 0.81);
    }
  }
  write(`sounds/music/${score.name}.wav`, out, 0.66);
}

const cues = {
  "actors/skeleton_windup": [[0, 0.18, 640, 940, 0.7, 0.48], [0.09, 0.14, 990, 1040, 0.38, 0.2]],
  "actors/boar_windup": [[0, 0.33, 82, 152, 0.8, 0.58, 0.11, true]],
  "actors/ape_windup": [[0, 0.12, 170, 73, 0.62, 0.44], [0.12, 0.14, 221, 104, 0.65, 0.34]],
  "actors/shark_windup": [[0, 0.07, 480, 285, 0.65, 0.66], [0.12, 0.13, 710, 870, 0.52, 0.34]],
  "actors/phantom_windup": [[0, 0.38, 340, 660, 0.7, 0.22, 0.14, true], [0.13, 0.23, 720, 970, 0.37, 0.18]],
  "actors/knight_ready": [[0, 0.38, 210, 500, 0.82, 0.43, 0.10, true], [0.15, 0.28, 610, 740, 0.46, 0.27]],
  "actors/goblin_ready": [[0, 0.18, 139, 63, 0.75, 0.39], [0.21, 0.32, 83, 154, 0.82, 0.46, 0.09, true]],
  "actors/zombie_ready": [[0, 0.34, 171, 123, 0.62, 0.49, 0.07, true], [0.16, 0.29, 284, 407, 0.42, 0.6]],
  "actors/sweep": [[0, 0.22, 1250, 440, 0.7, 0.66], [0.024, 0.15, 287, 160, 0.52, 0.35]],
  "actors/rush": [[0, 0.34, 138, 79, 0.83, 0.55, 0.038, true]],
  "actors/slam": [[0, 0.38, 105, 43, 0.92, 0.33], [0, 0.16, 480, 182, 0.62, 0.81], [0.09, 0.27, 82, 39, 0.34, 0.5]],
  "actors/hostile_shot": [[0, 0.17, 1050, 235, 0.82, 0.54], [0, 0.09, 312, 173, 0.65, 0.43]],
  "actors/blight": [[0, 0.35, 205, 113, 0.82, 0.62, 0.028, true], [0.13, 0.25, 580, 337, 0.42, 0.7]],
  "actors/shield_hit": [[0, 0.15, 1290, 830, 0.73, 0.32], [0.018, 0.20, 680, 465, 0.46, 0.25]],
  "weapons/impact_stone": [[0, 0.08, 515, 150, 0.67, 0.81]],
  "weapons/impact_target": [[0, 0.105, 250, 108, 0.71, 0.46]],
  "weapons/ricochet": [[0, 0.11, 1710, 810, 0.67, 0.3]],
  "weapons/reflect": [[0, 0.17, 705, 1560, 0.66, 0.16]],
};
for (const [path, parts] of Object.entries(cues)) {
  const out = buffer(Math.max(...parts.map(([start, length]) => start + length)) + 0.035);
  for (const part of parts) sweep(out, ...part);
  write(`sounds/${path}.wav`, out, 0.64, true);
}

function chime(name, pitches, spacing, length, gain) {
  const out = buffer(spacing * (pitches.length - 1) + length + 0.025);
  for (const [index, pitch] of pitches.entries()) {
    note(out, spacing * index, length, pitch, 0.75, 0, "glass");
  }
  write(`sounds/ui/${name}.wav`, out, gain, true);
}
chime("portal_hover", [81], 0.035, 0.09, 0.27);
chime("portal_confirm", [69, 76, 81], 0.038, 0.18, 0.43);
chime("portal_back", [76, 69], 0.06, 0.15, 0.40);
chime("reward_pickup", [74, 81], 0.05, 0.16, 0.42);
chime("reward_room", [62, 69, 74], 0.09, 0.28, 0.50);
chime("reward_floor", [69, 76, 81, 84], 0.12, 0.44, 0.54);
chime("reward_victory", [57, 64, 69, 76, 81], 0.16, 0.61, 0.58);
