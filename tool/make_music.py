"""Makes the soft looping music for stories (assets/audio/story.ogg).

Written from scratch with simple synthesis, so the app ships no one else's
music. Run: python3 tool/make_music.py  (needs numpy and ffmpeg).
"""
import subprocess
import sys

import numpy as np

SR = 32000
BPM = 76
BEAT = 60 / BPM
BARS = 16
LEN = int(SR * BEAT * 4 * BARS)

# C major, Am, F, G - then Em, Am, Dm7, G (two rounds).
CHORDS = [
    [60, 64, 67], [57, 60, 64], [53, 57, 60], [55, 59, 62],
    [52, 55, 59], [57, 60, 64], [50, 53, 57, 60], [55, 59, 62],
]


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def place(buf, start, sig):
    """Adds sig into buf at start, wrapping round the end so the loop is seamless."""
    n = len(sig)
    i = start % LEN
    first = min(n, LEN - i)
    buf[i:i + first] += sig[:first]
    rest = n - first
    while rest > 0:
        k = min(rest, LEN)
        buf[:k] += sig[first:first + k]
        first += k
        rest -= k


def piano(m, dur, vel):
    t = np.arange(int(SR * dur)) / SR
    f = hz(m)
    tone = sum(a * np.sin(2 * np.pi * f * k * t) for k, a in [(1, 1.0), (2, 0.35), (3, 0.12), (4, 0.05)])
    env = np.minimum(1, t / 0.006) * np.exp(-t * (2.2 + m / 60))
    return vel * tone * env


def pad(ms, dur):
    t = np.arange(int(SR * dur)) / SR
    sig = np.zeros_like(t)
    for m in ms:
        f = hz(m - 12)
        for d in (-0.15, 0.15):
            sig += np.sin(2 * np.pi * (f + d) * t) * 0.5 + 0.12 * np.sin(2 * np.pi * 2 * (f + d) * t)
    a = 1.2
    env = np.clip(np.minimum(t / a, (dur - t) / a), 0, 1) ** 1.5
    return sig * env / len(ms) * 0.16


def main(out):
    left = np.zeros(LEN)
    right = np.zeros(LEN)
    bar = int(SR * BEAT * 4)
    rng = np.random.default_rng(7)
    pattern = [0, 1, 2, 1, 3, 2, 1, 2]  # eighth notes over the chord
    for b in range(BARS):
        ch = CHORDS[b % len(CHORDS)]
        p = pad(ch, BEAT * 4 + 2.4)
        place(left, b * bar, p)
        place(right, b * bar, p)
        notes = ch + [ch[0] + 12]
        for k, idx in enumerate(pattern):
            m = notes[idx % len(notes)] + 12
            vel = 0.22 * (1.0 if k % 4 == 0 else 0.75) * (0.9 + 0.2 * rng.random())
            s = piano(m, 2.6, vel)
            start = b * bar + int(k * SR * BEAT / 2)
            pan = 0.35 + 0.3 * (idx / 3)
            place(left, start, s * (1 - pan) * 1.4)
            place(right, start, s * pan * 1.4)
        # A low root note on each bar.
        place(left, b * bar, piano(ch[0] - 12, 3.5, 0.16))
        place(right, b * bar, piano(ch[0] - 12, 3.5, 0.16))
    # Simple room: a few soft echoes, wrapped too.
    for buf in (left, right):
        dry = buf.copy()
        for delay, gain in [(0.113, 0.22), (0.257, 0.15), (0.391, 0.1), (0.613, 0.06)]:
            buf += np.roll(dry, int(SR * delay)) * gain
    stereo = np.stack([left, right], 1)
    stereo /= np.max(np.abs(stereo)) * 1.12
    pcm = (stereo * 32767).astype('<i2').tobytes()
    subprocess.run(
        ['ffmpeg', '-y', '-loglevel', 'error', '-f', 's16le', '-ar', str(SR), '-ac', '2', '-i', '-',
         '-c:a', 'libvorbis', '-q:a', '2', out],
        input=pcm, check=True)


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'assets/audio/story.ogg')
