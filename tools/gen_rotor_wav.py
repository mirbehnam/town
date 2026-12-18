import numpy as np, wave, os
sr = 44100
duration = 4.0
n = int(sr * duration)
t = np.arange(n) / sr
rng = np.random.default_rng(4471)

# Periodic broadband rotor wash via frequency-domain shaping (exactly 4 s loop).
spec = rng.normal(0.0, 1.0, n // 2 + 1) + 1j * rng.normal(0.0, 1.0, n // 2 + 1)
freqs = np.fft.rfftfreq(n, 1.0 / sr)
shaping = np.zeros_like(freqs)
mask = freqs >= 35.0
shaping[mask] = (1.0 / (1.0 + (freqs[mask] / 220.0))) * (0.35 + 0.65 / (1.0 + ((freqs[mask] - 260.0) / 520.0) ** 2))
shaping[freqs < 35.0] = 0.0
noise = np.fft.irfft(spec * shaping, n)
noise /= max(1e-9, np.sqrt(np.mean(noise ** 2)))

# Steady engine / rotor harmonic bed. All frequencies are integer multiples of 0.25 Hz for a seamless loop.
engine = 0.0
for k, amp in [(1, 0.36), (2, 0.20), (3, 0.12), (4, 0.08), (6, 0.045), (8, 0.025)]:
    engine += amp * np.sin(2 * np.pi * (78.75 * k) * t + 0.35 * k)
engine += 0.22 * np.sin(2 * np.pi * 39.5 * t + 0.8)

# Continuous turbine whine, very quiet and stable.
turbine = 0.035 * np.sin(2 * np.pi * 1125.0 * t) + 0.018 * np.sin(2 * np.pi * 562.5 * t + 1.3)

# Rotor blade-pass ripple: fast blade thump (~11.25 Hz), no slow fly-by swell.
blade_pass = 0.5 + 0.5 * np.cos(2 * np.pi * 11.25 * t)
blade_shape = 0.88 + 0.12 * blade_pass
wash = noise * blade_shape

# Gentle cyclic harmonic that gives the rotor a steady "chop" without changing overall loudness.
chop = sum(a * np.sin(2 * np.pi * (11.25 * k) * t + p) for k, a, p in [(1, 0.10, 0.2), (2, 0.06, 1.1), (3, 0.03, 2.0)])

signal = 0.32 * engine + wash * 0.24 * (0.86 + 0.14 * blade_shape) + turbine + 0.035 * chop
# Keep a constant RMS envelope (no slow up/down swell).
window = int(sr * 0.5)
rms = np.sqrt(np.mean(signal ** 2))
signal = signal / max(1e-9, rms) * 0.22
peak = np.max(np.abs(signal))
if peak > 0.82:
    signal *= 0.82 / peak
pcm = np.clip(signal * 32767.0, -32768, 32767).astype('<i2')
out = 'audio/helicopter_rotor_steady.wav'
os.makedirs('audio', exist_ok=True)
with wave.open(out, 'wb') as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(pcm.tobytes())
print(out, 'samples', n, 'duration', duration, 'peak', float(np.max(np.abs(signal))), 'rms', float(np.sqrt(np.mean(signal**2))), 'seam_delta', int(pcm[0]) - int(pcm[-1]))
