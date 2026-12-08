// Run from the project root with node tools/generate_audio.mjs.
// Pass --music-only to refresh the score without rebuilding the sound effects.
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

function write(path, samples, peak, mono = false, rms = null) {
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
  let energy = 0;
  for (const track of samples) for (const value of track) {
    max = Math.max(max, Math.abs(value));
    if (rms !== null) energy += value * value;
  }
  const peakGain = max ? peak / max : 1;
  const measuredRms = Math.sqrt(energy / (samples.length * samples[0].length));
  const gain = rms !== null && measuredRms > 0 ? Math.min(peakGain, rms / measuredRms) : peakGain;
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

// The music is original and synthesized here. Each part is played into a
// circular buffer so decays and echoes continue across the loop point.
const chords = {
  minor: [0, 3, 7, 12], minor9: [0, 3, 7, 14], major: [0, 4, 7, 12],
  major7: [0, 4, 7, 11], sus: [0, 5, 7, 14], fifth: [0, 7, 12, 19],
  uneasy: [0, 3, 6, 12],
};

const scores = [
  {
    name: "portal_at_rest", bpm: 64, bar: 4, voice: "chime", octave: 12, rms: 0.10,
    harmony: [[50, "minor9"], [46, "major7"], [53, "major"], [48, "sus"],
      [50, "minor9"], [46, "major7"], [43, "minor9"], [45, "sus"]],
    phrases: [[[0.25, 0, 1.5], [1.7, 1, 1.25], [2.65, 2, 1.6]],
      [[0.5, 3, 1.45], [2.0, 2, 1.3], [3.25, 1, 1.6]]],
    bass: [[0, 0, 3.6]], pad: 0.10, echo: 0.78,
  },
  {
    name: "forest", bpm: 96, bar: 4, voice: "pluck", octave: 12, rms: 0.13,
    harmony: [[50, "minor"], [55, "major"], [53, "major7"], [48, "major"],
      [50, "minor"], [55, "major"], [46, "major7"], [48, "sus"]],
    phrases: [[[0, 0, 0.8], [0.75, 1, 0.5], [1.5, 2, 0.75], [2.75, 3, 1.1]],
      [[0.25, 2, 0.65], [1.25, 1, 0.6], [2, 0, 0.8], [3.5, 1, 0.6]]],
    bass: [[0, 0, 1.15], [1.75, 2, 0.75], [3, 0, 0.7]], pad: 0.055, echo: 0.33,
    drums: [[0, 0.12], [2.5, 0.08]], ticks: [[1, 0.045], [3, 0.055]],
  },
  {
    name: "ice", bpm: 76, bar: 4, voice: "ice_bell", octave: 24, rms: 0.115,
    harmony: [[54, "minor9"], [50, "major7"], [57, "sus"], [52, "major"],
      [54, "minor9"], [50, "major7"], [52, "sus"], [49, "fifth"]],
    phrases: [[[0.4, 2, 1.2], [2.9, 3, 1.3]],
      [[0, 1, 1.2], [1.55, 0, 1.1], [3.0, 2, 1.5]]],
    bass: [[0, 0, 3.6]], pad: 0.10, echo: 0.62,
  },
  {
    name: "frozen_ruins", bpm: 88, bar: 4, voice: "reed", octave: 12, rms: 0.125,
    harmony: [[47, "minor"], [48, "major7"], [47, "uneasy"], [45, "sus"],
      [47, "minor9"], [50, "minor"], [48, "major7"], [46, "uneasy"]],
    phrases: [[[0, 0, 0.5], [0.5, 1, 0.7], [2.25, 2, 0.9]],
      [[0.75, 3, 0.64], [2, 2, 0.6], [3.15, 1, 0.6]]],
    bass: [[0, 0, 1.75], [2.5, 0, 0.9]], pad: 0.07, echo: 0.5,
    drums: [[0, 0.15], [2.5, 0.08]], ticks: [[1.25, 0.055], [3.65, 0.05]],
  },
  {
    name: "dark_knight", bpm: 128, bar: 4, voice: "brass", octave: 12, rms: 0.143,
    harmony: [[50, "minor"], [50, "fifth"], [46, "major"], [45, "sus"],
      [50, "minor"], [48, "major"], [46, "major"], [45, "fifth"]],
    phrases: [[[0, 0, 0.65], [0.75, 0, 0.5], [1.5, 1, 0.55], [2.25, 2, 0.9]],
      [[0, 3, 0.9], [1.5, 2, 0.55], [2.5, 1, 0.7], [3.5, 0, 0.42]]],
    bass: [[0, 0, 0.65], [0.75, 0, 0.4], [1.5, 2, 0.5], [2.25, 0, 0.65], [3.25, 0, 0.5]],
    pad: 0.058, echo: 0.38, drums: [[0, 0.24], [1.5, 0.1], [2.25, 0.19], [3.5, 0.11]],
    ticks: [[1, 0.105], [3, 0.10]],
  },
  {
    name: "goblin_giant", bpm: 172, bar: 6, voice: "mallet", octave: 7, rms: 0.138,
    harmony: [[43, "fifth"], [43, "minor"], [46, "major"], [41, "sus"],
      [43, "minor"], [48, "fifth"], [46, "major"], [42, "uneasy"]],
    phrases: [[[0, 0, 1.15], [1, 0, 0.65], [3, 2, 1.2]],
      [[0.5, 1, 0.65], [2, 2, 0.8], [3, 0, 1.1], [4.5, 1, 0.8]]],
    bass: [[0, 0, 1.65], [3, 0, 1.45]], pad: 0.05, echo: 0.65,
    drums: [[0, 0.32], [3, 0.24], [4, 0.12]], ticks: [[2, 0.085], [5, 0.11]],
  },
  {
    name: "zombie_man", bpm: 188, bar: 7, voice: "reed", octave: 12, rms: 0.14,
    harmony: [[42, "uneasy"], [43, "major"], [42, "minor"], [40, "sus"],
      [42, "uneasy"], [45, "fifth"], [43, "major7"], [41, "uneasy"]],
    phrases: [[[0, 0, 0.7], [1.15, 1, 0.65], [2.5, 0, 0.73], [4.5, 2, 0.7], [6, 1, 0.6]],
      [[0, 3, 0.8], [2, 1, 0.55], [3, 1, 0.56], [4, 2, 0.72], [5.65, 0, 0.75]]],
    bass: [[0, 0, 1.2], [2, 0, 1.3], [4, 2, 1.05], [6, 0, 0.55]],
    pad: 0.056, echo: 0.5, drums: [[0, 0.22], [2, 0.15], [4, 0.19], [6, 0.15]],
    ticks: [[1.5, 0.095], [3.5, 0.085], [5, 0.07]],
  },
];

function scoreNote(out, start, length, pitch, amount, pan, voice) {
  const hz = 440 * 2 ** ((pitch - 69) / 12);
  layer(out, start, length, pan, (time, progress) => {
    const phase = tau * hz * time;
    const attack = voice === "pad" ? 0.30 : voice === "brass" ? 0.05 : 0.012;
    const edge = Math.min(1, time / attack) * Math.min(1, (1 - progress) * 6);
    const fundamental = Math.sin(phase);
    let tone;
    switch (voice) {
      case "pad":
        tone = fundamental + 0.17 * Math.sin(phase * 2) + 0.14 * Math.sin(phase * 1.004);
        tone *= 0.87 + 0.13 * Math.sin(tau * 0.37 * time);
        break;
      case "chime":
      case "ice_bell":
        tone = Math.exp(-time * 2.1) * fundamental;
        tone += 0.27 * Math.exp(-time * 6) * Math.sin(phase * (voice === "ice_bell" ? 2.73 : 2.015));
        tone += 0.12 * Math.exp(-time * 11) * Math.sin(phase * 3.97);
        break;
      case "reed":
        tone = 0.76 * Math.sin(phase + 0.35 * Math.sin(phase * 2)) + 0.17 * Math.sin(phase * 2.006);
        tone *= Math.exp(-progress * 1.3);
        break;
      case "brass":
        tone = 0.76 * fundamental + 0.22 * Math.sin(phase * 2) + 0.12 * Math.sin(phase * 3);
        tone *= 0.84 + 0.16 * Math.sin(tau * 4.5 * time);
        break;
      case "mallet":
        tone = Math.exp(-time * 5.2) * fundamental + 0.28 * Math.exp(-time * 13) * Math.sin(phase * 3.91);
        break;
      default:
        tone = (0.82 * fundamental + 0.20 * Math.sin(phase * 2) +
          0.16 * Math.exp(-time * 9) * Math.sin(phase * 3)) * Math.exp(-time * 4.5);
    }
    return amount * edge * tone;
  });
}

for (const score of scores) {
  const beat = 60 / score.bpm;
  const bars = score.harmony.length * 2;
  const out = buffer(bars * score.bar * beat);
  for (let bar = 0; bar < bars; bar++) {
    const at = bar * score.bar * beat;
    const [root, harmony] = score.harmony[bar % score.harmony.length];
    const chord = chords[harmony];
    for (const [index, interval] of chord.slice(0, 3).entries()) {
      scoreNote(out, at + beat * index * 0.19, beat * (score.bar + 0.5),
        root + interval + (index === 0 ? 0 : 12), score.pad, (index - 1) * 0.48, "pad");
    }
    for (const [step, degree, length] of score.bass) {
      scoreNote(out, at + beat * step, beat * length, root - 12 + chord[degree], 0.22, 0, "pluck");
    }
    const phrase = score.phrases[(bar + Math.floor(bar / 8)) % 2];
    for (const [index, [step, degree, length]] of phrase.entries()) {
      if (bar === bars - 1 && index === phrase.length - 1) continue;
      const pitch = root + score.octave + chord[degree];
      const pan = index % 2 ? 0.26 : -0.28;
      scoreNote(out, at + beat * step, beat * length, pitch, 0.22, pan, score.voice);
      scoreNote(out, at + beat * (step + score.echo), beat * length, pitch, 0.044, -pan * 2, score.voice);
    }
    for (const [step, gain] of score.drums ?? []) {
      sweep(out, at + beat * step, 0.21, 105, 43, gain, 0.07, 0.014);
    }
    for (const [step, gain] of score.ticks ?? []) {
      sweep(out, at + beat * step, 0.09, 370, 160, gain, 0.52);
    }
  }
  write(`sounds/music/${score.name}.wav`, out, 0.56, false, score.rms);
}

if (process.argv.includes("--music-only")) process.exit(0);

// Keep the established sound effects reproducible when regenerating all audio.
noise = 2982560281;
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
