#!/usr/bin/env python3
"""Mochi 30s Launch Film — Tactile SFX Palette + CC-BY BGM (Kevin MacLeod - Cloud Dancer)."""
import os
import sys
import subprocess
import wave
import numpy as np

SKILL_SCRIPTS = "/Users/huchenrui/.gemini/config/skills/onetake/scripts"
sys.path.insert(0, SKILL_SCRIPTS)
from sfx_palette import Score, air, glass, wood, sub, bubble, SR, sat, hp, lp

HERE = os.path.dirname(os.path.abspath(__file__))
BGM_PATH = os.path.join(HERE, "assets", "bgm_cloud_dancer.mp3")
OUT_WAV = os.path.join(HERE, "mix.wav")
DUR = 30.0


def load_bgm(path, dur, offset=0.0):
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error",
        "-ss", str(offset), "-t", str(dur),
        "-i", path,
        "-ac", "2", "-ar", str(SR), "-f", "f32le", "-"
    ])
    y = np.frombuffer(raw, np.float32).reshape(-1, 2).copy()
    n = int(SR * dur)
    if len(y) < n:
        pad = np.zeros((n - len(y), 2), dtype=np.float32)
        y = np.vstack([y, pad])
    return y[:n]


def main():
    s = Score(dur=DUR, T60=1.0)

    # ── Tactile SFX Events ──
    s.place(bubble(480, 0.20), t=2.25, gain=0.22, pan=0.0, send=0.35)
    # Hotkey press (⌥ + Space)
    s.place(wood(210, 0.09), t=3.82, gain=0.45, pan=0.0, send=0.18)
    s.place(wood(165, 0.08), t=3.88, gain=0.32, pan=0.0, send=0.18)
    # Notch expands (4.00s)
    s.place(air(0.45, 220, 2600, 1.3, 0.4), t=3.98, gain=0.55, pan=0.0, send=0.55)
    s.place(sub(58, 0.70), t=4.00, gain=0.72, pan=0.0, send=0.30)

    # Config drawer click (6.55s)
    s.place(wood(240, 0.08), t=6.55, gain=0.36, pan=-0.25, send=0.15)
    s.place(glass(880, 0.45, 0.5), t=6.58, gain=0.18, pan=-0.25, send=0.45)

    # Sparse typing ticks (7.65..9.35s, ~5 gentle hits)
    for k, tt in enumerate([7.68, 8.02, 8.38, 8.76, 9.14]):
        s.place(wood(230 + (k % 3) * 28, 0.06), t=tt, gain=0.16, pan=-0.1, send=0.12)

    # Send prompt (9.85s)
    s.place(bubble(580, 0.22), t=9.85, gain=0.38, pan=0.35, send=0.30)
    s.place(glass(1046, 0.55, 0.45), t=9.87, gain=0.20, pan=0.35, send=0.45)

    # Switch to Multi-Terminal (11.45s)
    s.place(air(0.38, 320, 2200, 1.3, 0.45), t=11.42, gain=0.48, pan=-0.3, send=0.50, pan_to=0.3)
    s.place(wood(200, 0.09), t=11.45, gain=0.36, pan=0.0, send=0.20)
    s.place(sub(68, 0.45), t=11.50, gain=0.42, pan=0.0, send=0.25)

    # Click tag filter (14.45s)
    s.place(wood(220, 0.08), t=14.45, gain=0.35, pan=-0.2, send=0.15)
    s.place(glass(784, 0.50, 0.5), t=14.47, gain=0.20, pan=-0.2, send=0.45)

    # Switch to Extension Center (18.45s)
    s.place(air(0.38, 280, 2400, 1.3, 0.45), t=18.42, gain=0.48, pan=-0.3, send=0.50, pan_to=0.3)
    s.place(glass(988, 0.50, 0.5), t=18.45, gain=0.22, pan=0.3, send=0.45)

    # Install Skill & MCP (21.85s & 22.45s)
    s.place(bubble(620, 0.22), t=21.85, gain=0.40, pan=-0.3, send=0.30)
    s.place(glass(1174, 0.60, 0.55), t=21.87, gain=0.22, pan=-0.3, send=0.50)
    s.place(bubble(680, 0.22), t=22.45, gain=0.42, pan=0.05, send=0.30)
    s.place(glass(1318, 0.65, 0.55), t=22.47, gain=0.24, pan=0.05, send=0.50)

    # Collapse back to Notch (25.00s)
    s.place(air(0.50, 2600, 260, 1.3, 0.35), t=24.98, gain=0.58, pan=0.0, send=0.55)
    s.place(sub(52, 0.85), t=25.00, gain=0.78, pan=0.0, send=0.35)

    # Wordmark lockup (27.05s)
    s.place(sub(64, 0.70), t=27.05, gain=0.48, pan=0.0, send=0.25)
    s.place(glass(523.25, 1.1, 0.35), t=27.08, gain=0.18, pan=0.0, send=0.55)

    sfx = s.mix(peak_db=-6.0)

    # ── BGM with Envelope & Ducking ──
    bgm = load_bgm(BGM_PATH, DUR, offset=0.0)
    t_arr = np.arange(len(bgm)) / SR

    # BGM enters softly at 0.0, swells at 4.0s notch open, breathes down at 23.3..25.0s, fades out 27.8..29.8s
    env = np.ones(len(bgm), dtype=np.float32) * 0.20
    # Intro quiet (0..3.8s)
    env[t_arr < 3.8] = 0.06
    ramp_in = (t_arr >= 3.8) & (t_arr < 4.3)
    env[ramp_in] = 0.06 + 0.14 * ((t_arr[ramp_in] - 3.8) / 0.5)
    # Near-silence breath (23.3..25.0s)
    breath = (t_arr >= 23.3) & (t_arr < 25.0)
    env[breath] = 0.05
    # Outro fade (27.6..29.8s)
    out_mask = (t_arr >= 27.6) & (t_arr < 29.8)
    env[out_mask] = 0.20 * (1.0 - (t_arr[out_mask] - 27.6) / 2.2)
    env[t_arr >= 29.8] = 0.0

    # Sidechain-like duck around major hits
    for th in [4.00, 11.45, 18.45, 25.00, 27.05]:
        d = np.exp(-np.maximum(0.0, t_arr - th) * 6.0) * (t_arr >= th)
        env *= (1.0 - 0.45 * d)

    bgm_ducked = bgm * env[:, None]

    # Combine SFX + BGM, gentle soft limit, target -3.8 dBFS peak
    mix = sfx * 0.85 + bgm_ducked
    mix = np.stack([hp(mix[:, c], 35) for c in (0, 1)], axis=1)
    mix = sat(mix / (np.abs(mix).max() + 1e-9) * 0.92, 1.25)
    peak = np.abs(mix).max() + 1e-9
    mix = mix / peak * (10 ** (-3.8 / 20.0))

    with wave.open(OUT_WAV, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(mix, -1.0, 1.0) * 32767).astype(np.int16).tobytes())

    print(f"Wrote {OUT_WAV}: {DUR}s, {len(s.events)} SFX events, peak -3.8 dBFS")


if __name__ == "__main__":
    main()
