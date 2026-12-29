"""Psychoacoustic procedural audio asset generator for Dots.

Synthesizes warm, low-fatigue 16-bit 44.1 kHz mono PCM WAV assets using only
the Python standard library (math, os, struct, wave). Timbres are modeled on
soft rosewood marimba, kalimba, glass-marimba chimes, and warm celesta/harp
blooms with click-free raised-cosine attacks, natural partial-dependent
exponential decay, and Fletcher-Munson-balanced headroom (~0.65 peak).
"""

import math
import os
import struct
import wave

SAMPLE_RATE = 44100
TWO_PI = 2.0 * math.pi

# C5 pentatonic scale for rapid grid step taps (step_0 .. step_7)
STEP_FREQS = [
    523.25,   # C5
    587.33,   # D5
    659.25,   # E5
    783.99,   # G5
    880.00,   # A5
    1046.50,  # C6
    1174.66,  # D6
    1318.51,  # E6
]

# 10-note C major pentatonic ascent for numbered checkpoint chimes (node_hit_1 .. node_hit_10)
# Aligned with docs/DESIGN_RESEARCH.md §6.2 (2 octaves of C major pentatonic: C5 .. A6)
NODE_HIT_FREQS = [
    523.25,   # 1: C5
    587.33,   # 2: D5
    659.25,   # 3: E5
    783.99,   # 4: G5
    880.00,   # 5: A5
    1046.50,  # 6: C6
    1174.66,  # 7: D6
    1318.51,  # 8: E6
    1567.98,  # 9: G6
    1760.00,  # 10: A6
]


def hann_attack(t: float, attack_s: float) -> float:
    """Click-free raised-cosine fade-in from 0 to 1 over attack_s seconds."""
    if t <= 0.0:
        return 0.0
    if attack_s <= 0.0 or t >= attack_s:
        return 1.0
    return 0.5 * (1.0 - math.cos(math.pi * t / attack_s))


def hann_tail_fade(samples: list[float], fade_s: float) -> None:
    """Apply a smooth raised-cosine fade-out to the end of a sample buffer."""
    fade_samples = min(len(samples), max(1, int(fade_s * SAMPLE_RATE)))
    start = len(samples) - fade_samples
    for i in range(fade_samples):
        u = i / float(fade_samples)
        gain = 0.5 * (1.0 + math.cos(math.pi * u))
        samples[start + i] *= gain
    if samples:
        samples[-1] = 0.0


def remove_dc_and_normalize(samples: list[float], target_peak: float = 0.65) -> list[float]:
    """Remove any residual DC offset and normalize peak amplitude safely."""
    if not samples:
        return samples
    mean = sum(samples) / float(len(samples))
    centered = [s - mean for s in samples]
    # Re-apply a tiny 2ms edge taper after DC shift so endpoints stay strictly zero
    edge = min(len(centered) // 4, int(0.002 * SAMPLE_RATE))
    for i in range(edge):
        g = 0.5 * (1.0 - math.cos(math.pi * i / float(edge)))
        centered[i] *= g
        centered[-1 - i] *= g
    peak = max(abs(s) for s in centered)
    if peak < 1e-9:
        return [0.0] * len(centered)
    scale = target_peak / peak
    return [s * scale for s in centered]


def write_wav(filepath: str, samples: list[float]) -> None:
    """Write floating-point samples in [-1.0, 1.0] to a 16-bit 44.1 kHz mono WAV."""
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    clamped = []
    for s in samples:
        if s > 0.999:
            s = 0.999
        elif s < -0.999:
            s = -0.999
        clamped.append(int(round(s * 32767.0)))
    raw = struct.pack(f"<{len(clamped)}h", *clamped)
    with wave.open(filepath, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(raw)


def add_marimba_tap(
    buf: list[float],
    start_s: float,
    freq: float,
    gain: float = 1.0,
    tau_fund: float = 0.036,
    attack_s: float = 0.003,
) -> None:
    """Add a warm rosewood marimba / kalimba pluck into buf starting at start_s."""
    start_idx = int(start_s * SAMPLE_RATE)
    # High notes need gentler upper partials to stay warm and fatigue-free
    high_rolloff = max(0.35, min(1.0, 720.0 / max(freq, 260.0)))

    # Modal partials: (ratio, relative_amp, decay_tau)
    partials = [
        (0.5, 0.07 * high_rolloff, tau_fund * 0.55),     # subtle warm body resonance
        (1.0, 1.00, tau_fund),                           # warm fundamental
        (2.0, 0.24 * high_rolloff, tau_fund * 0.44),     # soft 2nd harmonic
        (3.0, 0.075 * high_rolloff, tau_fund * 0.25),    # gentle 3rd harmonic
        (3.98, 0.042 * high_rolloff, 0.0055),            # woody marimba bar overtone
    ]

    # Soft wooden mallet body knock frequency
    knock_freq = min(340.0, max(210.0, freq * 0.45))

    total = len(buf)
    for i in range(start_idx, total):
        t = (i - start_idx) / float(SAMPLE_RATE)
        if t > tau_fund * 7.5 and t > 0.06:
            break
        env_atk = hann_attack(t, attack_s)
        # Subtle physical bar deflection settling into pitch during first ~4ms
        pitch_bend = 1.0 + 0.004 * math.exp(-t / 0.0035)
        phase_base = TWO_PI * freq * t * pitch_bend

        val = 0.0
        for ratio, amp, tau in partials:
            if ratio * freq < SAMPLE_RATE * 0.42:
                val += amp * math.exp(-t / tau) * math.sin(phase_base * ratio)

        # Warm wooden mallet transient (non-harsh, damped low-mid thock)
        if t < 0.025:
            mallet_env = hann_attack(t, 0.0012) * math.exp(-t / 0.0042)
            mallet = (
                0.055 * math.sin(TWO_PI * knock_freq * t)
                + 0.025 * math.sin(TWO_PI * (knock_freq * 1.63) * t)
            )
            val += mallet_env * mallet

        buf[i] += gain * env_atk * val


def synthesize_step(freq: float, index: int) -> list[float]:
    """Synthesize a crisp, delicate ~110ms wooden marimba step tap."""
    duration_s = 0.125
    buf = [0.0] * int(duration_s * SAMPLE_RATE)
    # Slightly crisper decay on upper notes, like a real xylophone/marimba
    tau = 0.038 - 0.0012 * index
    add_marimba_tap(buf, start_s=0.0, freq=freq, gain=1.0, tau_fund=tau, attack_s=0.0028)
    hann_tail_fade(buf, fade_s=0.018)
    # Subtle Fletcher-Munson equal-loudness balance across C5..E6
    target_peak = 0.65 - 0.012 * index
    return remove_dc_and_normalize(buf, target_peak=target_peak)


def synthesize_node_hit(freq: float, index: int) -> list[float]:
    """Synthesize a lush resonant glass-marimba checkpoint chime (~280ms decay)."""
    duration_s = 0.34
    buf = [0.0] * int(duration_s * SAMPLE_RATE)
    # Stronger upper-harmonic roll-off on high chimes (C6..A6) keeps timbre silky and warm
    high_rolloff = max(0.18, min(1.0, 580.0 / max(freq, 400.0)))
    # Subtle warm sub-octave wooden body grows gently on higher chimes to prevent thinness
    sub_weight = 0.14 + 0.014 * index
    knock_freq = min(320.0, max(200.0, freq * 0.32))

    for i in range(len(buf)):
        t = i / float(SAMPLE_RATE)
        atk_main = hann_attack(t, 0.0038)
        # Delayed soft bloom on upper octave and fifth overtones
        atk_octave = hann_attack(t, 0.015)
        atk_fifth = hann_attack(t, 0.022)

        pitch_settle = 1.0 + 0.0028 * math.exp(-t / 0.004)
        w = TWO_PI * freq * t * pitch_settle

        # Warm sub-octave wooden resonance cushion
        sub = sub_weight * math.exp(-t / 0.095) * math.sin(0.5 * w)

        # Warm fundamental with subtle vibraphone shimmer
        fund = 1.00 * math.exp(-t / 0.112) * 0.5 * (
            math.sin(w * 1.0009) + math.sin(w * 0.9991)
        )

        # Lush octave bloom with gentle acoustic shimmer detune
        oct_env = atk_octave * math.exp(-t / 0.092)
        octave = (
            0.28
            * high_rolloff
            * oct_env
            * 0.5
            * (math.sin(2.0 * w * 1.0014) + math.sin(2.0 * w * 0.9986))
        )

        # Soft fifth overtone bloom (1.5x pure fifth below octave for warm glass resonance)
        fifth_env = atk_fifth * math.exp(-t / 0.085)
        fifth = 0.18 * high_rolloff * fifth_env * math.sin(1.5 * w)

        # Delicate short glass ping (3rd harmonic, strongly tamed on high notes)
        ping = 0.06 * high_rolloff * math.exp(-t / 0.022) * math.sin(3.0 * w)

        # Soft wooden mallet knock on impact
        mallet = 0.0
        if t < 0.026:
            mallet_env = hann_attack(t, 0.0015) * math.exp(-t / 0.0045)
            mallet = mallet_env * 0.05 * math.sin(TWO_PI * knock_freq * t)

        buf[i] = atk_main * (sub + fund + ping) + octave + fifth + mallet

    hann_tail_fade(buf, fade_s=0.048)
    # Gentle Fletcher-Munson equal-loudness taper from C5 (0.65) to A6 (0.54)
    target_peak = 0.65 - 0.012 * index
    return remove_dc_and_normalize(buf, target_peak=target_peak)


def synthesize_undo() -> list[float]:
    """Synthesize a gentle descending wooden double-tick (~130ms, G4 -> E4)."""
    duration_s = 0.155
    buf = [0.0] * int(duration_s * SAMPLE_RATE)
    # G4 (392.00 Hz) followed softly by E4 (329.63 Hz)
    add_marimba_tap(buf, start_s=0.000, freq=392.00, gain=1.00, tau_fund=0.024, attack_s=0.003)
    add_marimba_tap(buf, start_s=0.052, freq=329.63, gain=0.80, tau_fund=0.032, attack_s=0.0035)
    hann_tail_fade(buf, fade_s=0.022)
    return remove_dc_and_normalize(buf, target_peak=0.62)


def synthesize_bump() -> list[float]:
    """Synthesize an ultra-soft muffled low wood thud (~90ms, ~150Hz damped sine)."""
    duration_s = 0.095
    buf = [0.0] * int(duration_s * SAMPLE_RATE)
    phase = 0.0
    phase2 = 0.0
    dt = 1.0 / float(SAMPLE_RATE)

    for i in range(len(buf)):
        t = i * dt
        # Smooth downward pitch thud from 166Hz settling gently to 136Hz
        inst_freq = 136.0 + 30.0 * math.exp(-t / 0.014)
        phase += TWO_PI * inst_freq * dt
        phase2 += TWO_PI * (inst_freq * 2.0) * dt

        env = hann_attack(t, 0.0038) * math.exp(-t / 0.022)
        # Subtle warm 2nd harmonic so tiny phone speakers still feel the muted wood tap
        body = math.sin(phase) + 0.12 * math.exp(-t / 0.010) * math.sin(phase2)
        buf[i] = env * body

    hann_tail_fade(buf, fade_s=0.016)
    return remove_dc_and_normalize(buf, target_peak=0.60)


def add_celesta_harp_note(
    buf: list[float],
    start_s: float,
    freq: float,
    gain: float,
    tau: float,
    attack_s: float = 0.005,
    shimmer: float = 0.0013,
) -> None:
    """Add a warm shimmering celesta/harp note into buf starting at start_s."""
    start_idx = int(start_s * SAMPLE_RATE)
    high_rolloff = max(0.32, min(1.0, 750.0 / max(freq, 260.0)))
    total = len(buf)

    for i in range(start_idx, total):
        t = (i - start_idx) / float(SAMPLE_RATE)
        atk = hann_attack(t, attack_s)
        bloom_atk = hann_attack(t, attack_s * 3.2)

        w = TWO_PI * freq * t
        # Warm chorus-shimmer fundamental
        fund = math.exp(-t / tau) * 0.5 * (
            math.sin(w * (1.0 + shimmer)) + math.sin(w * (1.0 - shimmer))
        )
        # Soft sub-octave harp body resonance (very gentle)
        sub = 0.08 * high_rolloff * math.exp(-t / (tau * 0.7)) * math.sin(0.5 * w)
        # Celesta 2nd harmonic bell bloom
        harm2 = (
            0.22
            * high_rolloff
            * bloom_atk
            * math.exp(-t / (tau * 0.62))
            * math.sin(2.0 * w)
        )
        # Delicate 3rd harmonic sparkle
        harm3 = 0.06 * high_rolloff * math.exp(-t / (tau * 0.34)) * math.sin(3.0 * w)

        buf[i] += gain * (atk * (fund + sub + harm3) + harm2)


def synthesize_hint() -> list[float]:
    """Synthesize a warm shimmering celesta/harp two-note bloom (E5 -> B5, ~420ms)."""
    duration_s = 0.45
    buf = [0.0] * int(duration_s * SAMPLE_RATE)
    # E5 (659.25 Hz) -> B5 (987.77 Hz) open perfect fifth
    add_celesta_harp_note(buf, start_s=0.000, freq=659.25, gain=0.88, tau=0.145, attack_s=0.005)
    add_celesta_harp_note(buf, start_s=0.092, freq=987.77, gain=1.00, tau=0.155, attack_s=0.006)
    hann_tail_fade(buf, fade_s=0.065)
    return remove_dc_and_normalize(buf, target_peak=0.64)


def synthesize_win() -> list[float]:
    """Synthesize a relaxing Dream Games-quality Cmaj9 chord arpeggio (~1.4s)."""
    duration_s = 1.45
    buf = [0.0] * int(duration_s * SAMPLE_RATE)

    # Soft low C4 pillow anchor for warmth
    add_celesta_harp_note(buf, start_s=0.000, freq=261.63, gain=0.34, tau=0.48, attack_s=0.014, shimmer=0.0010)

    # Ascending Cmaj9 arpeggio: C5 -> E5 -> G5 -> B5 -> D6 -> G6
    arpeggio = [
        (0.000, 523.25, 0.86, 0.42, 0.005),   # C5
        (0.074, 659.25, 0.82, 0.42, 0.005),   # E5
        (0.148, 783.99, 0.80, 0.43, 0.0055),  # G5
        (0.224, 987.77, 0.76, 0.45, 0.006),   # B5
        (0.304, 1174.66, 0.72, 0.46, 0.0065), # D6
        (0.388, 1567.98, 0.56, 0.48, 0.008),  # G6 (soft luminous top note)
    ]
    for start_s, freq, gain, tau, atk in arpeggio:
        add_celesta_harp_note(buf, start_s=start_s, freq=freq, gain=gain, tau=tau, attack_s=atk)
        # Subtle warm marimba wooden articulation on the first four notes
        if freq <= 1000.0:
            add_marimba_tap(buf, start_s=start_s, freq=freq, gain=gain * 0.22, tau_fund=0.045, attack_s=0.003)

    # Gentle warm shimmer sustain halo blooming underneath the resolved chord
    halo_freqs = [523.25, 783.99, 1174.66]  # C5, G5, D6
    for i in range(len(buf)):
        t = i / float(SAMPLE_RATE)
        if t < 0.22:
            continue
        dt_halo = t - 0.22
        halo_env = hann_attack(dt_halo, 0.28) * math.exp(-dt_halo / 0.52)
        halo = 0.0
        for f in halo_freqs:
            w = TWO_PI * f * t
            halo += 0.5 * (math.sin(w * 1.0018) + math.sin(w * 0.9982))
        buf[i] += 0.11 * halo_env * halo

    hann_tail_fade(buf, fade_s=0.26)
    return remove_dc_and_normalize(buf, target_peak=0.65)


def generate_all(output_dir: str) -> list[str]:
    """Generate all Dots psychoacoustic WAV assets into output_dir."""
    os.makedirs(output_dir, exist_ok=True)
    generated = []

    for idx, freq in enumerate(STEP_FREQS):
        path = os.path.join(output_dir, f"step_{idx}.wav")
        write_wav(path, synthesize_step(freq, idx))
        generated.append(path)

    for idx, freq in enumerate(NODE_HIT_FREQS, start=1):
        path = os.path.join(output_dir, f"node_hit_{idx}.wav")
        write_wav(path, synthesize_node_hit(freq, idx - 1))
        generated.append(path)

    singles = [
        ("undo.wav", synthesize_undo()),
        ("bump.wav", synthesize_bump()),
        ("hint.wav", synthesize_hint()),
        ("win.wav", synthesize_win()),
    ]
    for filename, samples in singles:
        path = os.path.join(output_dir, filename)
        write_wav(path, samples)
        generated.append(path)

    return generated


def main() -> None:
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    output_dir = os.path.join(repo_root, "assets", "audio")
    files = generate_all(output_dir)

    total_bytes = 0
    for path in files:
        size = os.path.getsize(path)
        total_bytes += size
        with wave.open(path, "rb") as wf:
            frames = wf.getnframes()
            rate = wf.getframerate()
            ch = wf.getnchannels()
            sw = wf.getsampwidth()
        dur_ms = (frames / float(rate)) * 1000.0
        print(
            f"  {os.path.basename(path):<16} {size:7d} B | {dur_ms:6.1f} ms | "
            f"{rate} Hz {sw * 8}-bit ch={ch}"
        )

    print(f"Generated {len(files)} WAV files in {output_dir} ({total_bytes / 1024.0:.1f} KB total)")


if __name__ == "__main__":
    main()
