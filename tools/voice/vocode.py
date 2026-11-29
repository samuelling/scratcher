"""Channel vocoder for LiveSkratch's built-in stabs. Modulator: an original ElevenLabs take.
Carrier: band-limited sawtooth (pitch we choose) blended with noise where the voice is unvoiced."""
import numpy as np, scipy.io.wavfile as w, scipy.signal as ss, sys, json
SR = 44100
def load(p):
    sr, x = w.read(p); x = x.astype(float) / 32768
    return x if x.ndim == 1 else x.mean(1)
def bands(n=20, lo=100, hi=8000):
    e = np.geomspace(lo, hi, n + 1); return list(zip(e[:-1], e[1:]))
def bp(lo, hi): return ss.butter(2, [lo, hi], 'bandpass', fs=SR, output='sos')
def envelope(x, cut=60):
    return ss.sosfiltfilt(ss.butter(2, cut, fs=SR, output='sos'), np.abs(x))
def saw(f0):   # band-limited saw by additive synthesis, per-sample f0 array
    ph = np.cumsum(2 * np.pi * f0 / SR); y = np.zeros_like(ph)
    kmax = int(9000 / f0.min())
    for k in range(1, kmax + 1):
        amp = (1 / k) * (k * f0 < 9000)
        y += amp * np.sin(k * ph)
    return y / np.max(np.abs(y))
def unvoiced(x, win=0.015):   # 0..1: share of energy above 3 kHz, smoothed
    hi = ss.sosfiltfilt(ss.butter(4, 3000, 'highpass', fs=SR, output='sos'), x)
    e_hi = envelope(hi, 40) ; e_all = envelope(x, 40) + 1e-6
    r = np.clip((e_hi / e_all - 0.25) / 0.35, 0, 1)
    return ss.sosfiltfilt(ss.butter(1, 30, fs=SR, output='sos'), r)
def vocode(mod, f0, stretch=1.0, sib=0.5, noise_mix=0.9, seed=1):
    # stretch > 1 stretches the modulator's band envelopes in time (the vowel holds longer), not its pitch
    rng = np.random.default_rng(seed)
    n = int(len(mod) * stretch)
    t_src = np.linspace(0, len(mod) - 1, n)
    uv = np.interp(t_src, np.arange(len(mod)), unvoiced(mod))
    car = (1 - noise_mix * uv) * saw(f0[:n]) + noise_mix * uv * rng.uniform(-1, 1, n) * 1.6
    out = np.zeros(n)
    for lo, hi in bands():
        s = bp(lo, hi)
        env = envelope(ss.sosfilt(s, mod))
        env = np.interp(t_src, np.arange(len(mod)), env)
        out += ss.sosfilt(s, car) * env
    # sibilance pass-through: the voice's own top end keeps "f" and "sh" crisp
    top = ss.sosfilt(ss.butter(4, 5000, 'highpass', fs=SR, output='sos'), mod)
    top = np.interp(t_src, np.arange(len(mod)), top) if stretch != 1.0 else top
    out = out / (np.max(np.abs(out)) + 1e-9) + sib * top / (np.max(np.abs(top)) + 1e-9) * np.max(uv)
    return out / np.max(np.abs(out))
def fade(x, a=0.004, b=0.03):
    na, nb = int(a * SR), int(b * SR); x = x.copy()
    x[:na] *= np.linspace(0, 1, na); x[-nb:] *= np.linspace(1, 0, nb); return x
