#!/usr/bin/env python3
"""Synthesizes dampchat's own notification sounds (Droplet, Ping, Pop).

These are made from plain sine waves for dampchat and dedicated to the
public domain (CC0 1.0). Run from the repository root:

    python3 tool/sounds/synthesize.py

It writes WAVs to assets/sounds/. Android plays notification sounds from
res/raw, so convert each to Ogg there too (see assets/sounds/CREDITS.md).
"""
import os
import wave

import numpy as np

RATE = 44100
OUT = "assets/sounds"


def env(n, attack=0.004, decay=8.0):
    t = np.arange(n) / RATE
    a = np.clip(t / attack, 0, 1)
    return a * np.exp(-decay * t)


def tone(freqs, seconds, decay, partials=((1, 1.0),), attack=0.004):
    """A tone whose pitch follows [freqs] (one value per sample or a scalar)."""
    n = int(seconds * RATE)
    f = np.broadcast_to(np.asarray(freqs, dtype=float), (n,))
    phase = 2 * np.pi * np.cumsum(f) / RATE
    out = np.zeros(n)
    for mult, amp in partials:
        out += amp * np.sin(phase * mult)
    out *= env(n, attack, decay)
    # Taper the tail so a tone that hasn't fully decayed doesn't click.
    tail = min(n, int(0.05 * RATE))
    out[-tail:] *= np.linspace(1, 0, tail)
    return out


def place(buf, sound, at):
    i = int(at * RATE)
    buf[i : i + len(sound)] += sound[: len(buf) - i]


def droplet():
    # Two water drops: a fast upward chirp each, the second smaller.
    total = np.zeros(int(0.75 * RATE))
    for at, f0, f1, amp in ((0.0, 520, 1350, 1.0), (0.17, 700, 1700, 0.6)):
        n = int(0.32 * RATE)
        t = np.arange(n) / RATE
        sweep = f1 - (f1 - f0) * np.exp(-t / 0.018)
        place(total, amp * tone(sweep, 0.32, 14, ((1, 1), (2, 0.12))), at)
    return total


def ping():
    # A soft two-note bell, E6 then A6, with a little inharmonic shimmer.
    total = np.zeros(int(1.1 * RATE))
    bell = ((1, 1.0), (2.76, 0.18), (5.4, 0.05))
    place(total, tone(1318.5, 0.9, 6, bell), 0.0)
    place(total, 0.85 * tone(1760.0, 0.9, 5, bell), 0.11)
    return total


def pop():
    # A bubble pop: a short downward pitch drop with a soft click on top.
    n = int(0.22 * RATE)
    t = np.arange(n) / RATE
    sweep = 180 + 520 * np.exp(-t / 0.025)
    body = tone(sweep, 0.22, 26, ((1, 1), (2, 0.25)), attack=0.002)
    click = tone(2400, 0.02, 220, attack=0.0005) * 0.25
    out = np.zeros(int(0.3 * RATE))
    place(out, body, 0.0)
    place(out, click, 0.0)
    return out


def write(name, samples):
    samples = samples / np.max(np.abs(samples)) * 0.7
    # Fade the last 20 ms so nothing clicks at the end.
    fade = int(0.02 * RATE)
    samples[-fade:] *= np.linspace(1, 0, fade)
    data = (samples * 32767).astype("<i2").tobytes()
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)


if __name__ == "__main__":
    write("droplet", droplet())
    write("ping", ping())
    write("pop", pop())
