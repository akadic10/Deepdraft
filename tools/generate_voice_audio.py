"""Prepare the dwarves' recorded voices from local CC0 masters, reproducibly and offline.

Two banks (doc 41, "Company"): `chatter`, short runs of a man saying "blah" as if describing
something, played one after another while a dwarf has the turn in a chat; and `hello`, a man
saying "hey", "hello" and "yo", for two dwarves who pass. Sources, credits and each clip's edit
are in audio_sources/dwarf_voices/. Requires numpy; no network or audio decoder is needed.
The clips are mono 24 kHz PCM16, as the snores are, and keep the recordings' speed and pitch:
the game gives each dwarf its own pitch when it plays one (pitch_low and pitch_high in
data/audio/work_feedback.json).
"""
from pathlib import Path
import json
import wave
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT/'tools/audio_sources/dwarf_voices'
RATE = 24000


def master(name):
    with wave.open(str(SOURCE/name), 'rb') as reader:
        assert (reader.getnchannels(), reader.getsampwidth(), reader.getframerate()) == (1, 2, RATE)
        return np.frombuffer(reader.readframes(reader.getnframes()), dtype='<i2').astype(float)/32768


def loudness(samples, rate=RATE):
    """The A-weighted level of the loudest 125 ms, in dBFS: how loud a short sound is heard."""
    padded = np.pad(samples, rate//4)
    f2 = np.fft.rfftfreq(len(padded), 1/rate)**2
    weight = (12194.0**2*f2*f2)/((f2+20.6**2)*np.sqrt((f2+107.7**2)*(f2+737.9**2))*(f2+12194.0**2)+1e-30)*10**(2.0/20)
    weighted = np.fft.irfft(np.fft.rfft(padded)*weight, n=len(padded))[rate//4:-(rate//4)]
    window = min(len(weighted), rate//8)
    power = np.convolve(weighted**2, np.ones(window)/window, mode='valid')
    return float(10*np.log10(power.max()+1e-12))


def sound(profile):
    source = master(profile['master'])
    start, end = [round(t*RATE) for t in profile['region_seconds']]
    samples = source[start:end].copy()
    assert len(samples) == end-start
    return prepare(samples, profile)


def prepare(samples, profile):
    """A cropped stretch as a clip: DC removed, gently filtered, edge-faded and set to its level."""
    samples = samples - samples.mean()
    padding = round(RATE*.1)
    padded = np.pad(samples, padding, mode='reflect')
    frequencies = np.fft.rfftfreq(len(padded), 1/RATE)
    high_pass = 1/np.sqrt(1+(profile['high_pass_hz']/np.maximum(frequencies, 1e-6))**4)
    low_pass = 1/np.sqrt(1+(frequencies/profile['low_pass_hz'])**8)
    samples = np.fft.irfft(np.fft.rfft(padded)*high_pass*low_pass, n=len(padded))[padding:-padding]
    samples -= samples.mean()
    attack = round(profile['fade_in_seconds']*RATE)
    release = round(profile['fade_out_seconds']*RATE)
    samples[:attack] *= np.sin(np.linspace(0, np.pi/2, attack))**2
    samples[-release:] *= np.cos(np.linspace(0, np.pi/2, release))**2
    # Every clip of a bank is heard equally loud: the same level in its loudest eighth of a second.
    samples *= min(10**((profile['loud_db']-loudness(samples))/20), profile['peak_ceiling']/abs(samples).max())
    assert np.isfinite(samples).all() and abs(samples).max() <= .7
    assert abs(samples[0]) < 1e-6 and abs(samples[-1]) < 1e-6
    return samples


def write(path, samples):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), 'wb') as writer:
        writer.setparams((1, 2, RATE, len(samples), 'NONE', 'not compressed'))
        writer.writeframes(np.round(samples*32767).astype('<i2').tobytes())


if __name__ == '__main__':
    for name, profile in json.loads((SOURCE/'source.json').read_text(encoding='utf-8'))['clips'].items():
        samples = sound(profile)
        write(ROOT/profile['output'], samples)
        print(f'{name}: {len(samples)/RATE:.3f}s, loud={loudness(samples):.1f} dB, RMS={np.sqrt(np.mean(samples**2)):.4f}, peak={abs(samples).max():.4f}')
