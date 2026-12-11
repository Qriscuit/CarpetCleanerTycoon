"""Build original, sample-free Gym interaction sounds offline.

Requires NumPy. Produces mono 44.1 kHz PCM16 WAV assets, a labelled audition
timeline, and quantitative peak/DC/loop-seam checks. No runtime synthesis.
"""
from __future__ import annotations

import json
from pathlib import Path
import re
import wave

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "CarpetToy" / "assets" / "audio" / "gym"
REPORT = ROOT / "build" / "gym-audio"
SR = 44100
RNG = np.random.default_rng(2026102509)


def times(seconds: float) -> np.ndarray:
    return np.arange(round(seconds * SR), dtype=np.float64) / SR


def noise(seconds: float, low: float, high: float) -> np.ndarray:
    """Circular spectral filtering gives a true periodic bed, without a splice."""
    n = round(seconds * SR)
    f = np.fft.rfftfreq(n, 1 / SR)
    transfer = (1 - np.exp(-(f / low) ** 4)) * np.exp(-(f / high) ** 6)
    result = np.fft.irfft(np.fft.rfft(RNG.standard_normal(n)) * transfer, n=n)
    return result / max(float(np.std(result)), 1e-12)


def envelope(t: np.ndarray, attack: float, decay: float, release: float) -> np.ndarray:
    duration = len(t) / SR
    a = .5 - .5 * np.cos(np.pi * np.clip(t / attack, 0, 1))
    r = .5 - .5 * np.cos(np.pi * np.clip((duration - t - 1 / SR) / release, 0, 1))
    return a * np.exp(-t / decay) * r


def tone(seconds: float, frequency: float, decay: float = .12,
         attack: float = .003, harmonics: tuple[float, ...] = (1, .18, .035)) -> np.ndarray:
    t = times(seconds)
    body = sum(gain * np.sin(2 * np.pi * frequency * (index + 1) * t)
               for index, gain in enumerate(harmonics))
    return body * envelope(t, attack, decay, min(.055, seconds * .3))


def grains(seconds: float, count: int, low: float, high: float,
           grain_duration: float = .035) -> np.ndarray:
    result = np.zeros(round(seconds * SR))
    for at in np.sort(RNG.uniform(.002, max(.003, seconds - grain_duration - .005), count)):
        length = grain_duration * RNG.uniform(.6, 1.3)
        t = times(length)
        grain = noise(length, low, high) * envelope(t, .002, length * .25, length * .3)
        start = round(at * SR)
        n = min(len(grain), len(result) - start)
        result[start:start + n] += grain[:n] * RNG.uniform(.3, 1)
    return result


def finish(signal: np.ndarray, peak: float, looping: bool = False) -> np.ndarray:
    signal = np.asarray(signal, dtype=np.float64)
    if looping:
        signal -= signal.mean()
        # Select a quiet derivative for both startup and the repeating boundary.
        derivative = np.abs(signal - np.roll(signal, 1))
        index = int(np.argmin(derivative + .003 * np.abs(signal)))
        signal = np.roll(signal, -index)
    else:
        t = np.arange(len(signal)) / SR
        window = envelope(t, .0025, 1e8, min(.045, len(signal) / SR * .2))
        signal *= window
        signal -= signal.mean() / max(float(window.mean()), 1e-9) * window
        signal[0] = signal[-1] = 0.0
    signal *= peak / max(float(np.abs(signal).max()), 1e-12)
    assert np.isfinite(signal).all() and np.abs(signal).max() <= .50
    return signal


def write(path: Path, signal: np.ndarray, looping: bool = False) -> dict:
    pcm = np.rint(signal * 32767).astype("<i2")
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(SR)
        output.writeframes(pcm.tobytes())
    with wave.open(str(path), "rb") as source:
        assert source.getnchannels() == 1 and source.getsampwidth() == 2
        assert source.getframerate() == SR and source.getnframes() == len(pcm)
        decoded = np.frombuffer(source.readframes(source.getnframes()), dtype="<i2")
    assert np.array_equal(pcm, decoded)
    floating = decoded.astype(np.float64) / 32767
    peak = float(np.abs(floating).max())
    rms = float(np.sqrt(np.mean(floating ** 2)))
    seam = float(abs(floating[0] - floating[-1]))
    p999 = float(np.quantile(np.abs(np.diff(floating)), .999))
    assert peak < .51 and abs(float(floating.mean())) < .00004
    assert not np.any(np.abs(decoded.astype(np.int32)) >= 32767)
    if looping:
        assert seam <= max(p999, 1 / 32767), (path.name, seam, p999)
    else:
        assert decoded[0] == 0 and decoded[-1] == 0
    return {"name": path.stem, "file": path.relative_to(ROOT).as_posix(),
            "seconds": round(len(pcm) / SR, 4), "frames": len(pcm),
            "sample_rate": SR, "channels": 1, "bits": 16,
            "peak_dbfs": round(20 * np.log10(max(peak, 1e-12)), 2),
            "rms_dbfs": round(20 * np.log10(max(rms, 1e-12)), 2),
            "dc": round(float(floating.mean()), 9), "clipped_samples": 0,
            "loop": looping, "seam_jump": round(seam, 7),
            "interior_jump_p999": round(p999, 7), "bytes": path.stat().st_size}


def build() -> None:
    sounds: dict[str, tuple[np.ndarray, bool]] = {}
    duration = 4.0
    t = times(duration)
    slow = 1 + .055 * np.sin(2 * np.pi * t / duration) + .025 * np.sin(6 * np.pi * t / duration + .4)
    sounds["brush_loop"] = (finish((.8 * noise(duration, 150, 1900) + .15 * noise(duration, 900, 3200)) * slow, .30, True), True)
    sounds["roller_loop"] = (finish((.8 * noise(duration, 180, 1500) + .13 * noise(duration, 1000, 2600)) * (1 + .09 * np.sin(16 * np.pi * t / duration)), .27, True), True)
    motor = .30 * np.sin(2 * np.pi * 92 * t) + .11 * np.sin(2 * np.pi * 184 * t) + .035 * np.sin(2 * np.pi * 368 * t)
    sounds["vacuum_loop"] = (finish((.37 * noise(duration, 90, 2150) + motor) * slow, .30, True), True)
    sounds["hose_loop"] = (finish((.75 * noise(duration, 180, 3400) + .22 * noise(duration, 70, 750)) * (1 + .07 * np.sin(12 * np.pi * t / duration)), .29, True), True)
    sounds["squeegee_loop"] = (finish((.8 * noise(duration, 95, 1350) + .13 * noise(duration, 450, 2200)) * (1 + .10 * np.sin(8 * np.pi * t / duration)), .27, True), True)

    t = times(.27)
    mud = grains(.27, 9, 180, 2700, .033) + .32 * tone(.27, 135, .045)
    sounds["mud_release"] = (finish(mud, .38), False)
    t = times(.25)
    hammer = .70 * tone(.25, 430, .055) + .32 * tone(.25, 1220, .065, harmonics=(1, .03))
    hammer += .20 * noise(.25, 500, 4100) * envelope(t, .0015, .012, .04)
    sounds["hammer"] = (finish(hammer, .46), False)
    t = times(.52)
    fracture = .50 * grains(.52, 15, 800, 4700, .024)
    for frequency, gain in [(740, .30), (1173, .19), (1865, .12), (2679, .055)]:
        fracture += gain * tone(.52, frequency, .13, harmonics=(1, .015))
    sounds["crystal_break"] = (finish(fracture, .47), False)
    t = times(.29)
    sounds["hair_lift"] = (finish((noise(.29, 210, 2600) * envelope(t, .025, .09, .055) + .19 * tone(.29, 245, .055)), .31), False)
    t = times(.15)
    sounds["vacuum_pickup"] = (finish(noise(.15, 120, 1800) * envelope(t, .01, .035, .04) + .20 * tone(.15, 190, .025), .27), False)
    for name, rise in [("vacuum_start", True), ("vacuum_stop", False)]:
        t = times(.32)
        frequency = np.linspace(42 if rise else 92, 92 if rise else 42, len(t))
        phase = np.cumsum(2 * np.pi * frequency / SR)
        motor = np.sin(phase) * .42 + noise(.32, 110, 1800) * .25
        shape = envelope(t, .045 if rise else .008, .6 if rise else .10, .065)
        sounds[name] = (finish(motor * shape, .28), False)
    t = times(.22)
    sounds["sack_spawn"] = (finish(.7 * tone(.22, 145, .05) + noise(.22, 120, 1400) * envelope(t, .008, .045, .05), .35), False)
    sounds["sack_pickup"] = (finish(grains(.24, 7, 190, 2200, .045) + .23 * tone(.24, 185, .055), .30), False)
    sounds["sack_fill"] = (finish(grains(.31, 12, 180, 2300, .032) + .2 * tone(.31, 155, .045), .30), False)
    t = times(.33)
    drop = .75 * tone(.33, 115, .06) + .24 * tone(.33, 335, .075, harmonics=(1, .05))
    drop += .28 * noise(.33, 150, 1600) * envelope(t, .003, .025, .055)
    sounds["bin_drop"] = (finish(drop, .43), False)
    sounds["coin"] = (finish(tone(.12, 1244.5, .025, .002, (1, .06)), .24), False)
    complete = np.zeros(round(.90 * SR))
    for at, frequency, gain in [(0, 659.255, .65), (.105, 783.991, .50), (.21, 1046.502, .42)]:
        clip = tone(.65, frequency, .22, .018, (1, .045))
        start = round(at * SR)
        complete[start:start + len(clip)] += clip * gain
    sounds["complete"] = (finish(complete, .34), False)
    for name, frequency, seconds in [("ui_tool", 510, .095), ("ui_tab", 650, .11),
                                      ("ui_reset", 390, .15), ("ui_camera", 580, .10),
                                      ("ui_helper", 740, .13)]:
        clip = tone(seconds, frequency, .022, .003, (1, .07))
        if name == "ui_reset":
            clip += .15 * noise(seconds, 180, 1000) * envelope(times(seconds), .005, .025, .04)
        sounds[name] = (finish(clip, .22), False)

    DEST.mkdir(parents=True, exist_ok=True)
    REPORT.mkdir(parents=True, exist_ok=True)
    manifest = [write(DEST / (name + ".wav"), signal, loop) for name, (signal, loop) in sounds.items()]
    # Preserve editor-assigned UIDs while retaining the project's PCM16 mixer
    # convention. Godot 4.7 otherwise defaults new WAV imports to QOA.
    for name in sounds:
        sidecar = DEST / (name + ".wav.import")
        if sidecar.exists():
            text = sidecar.read_text(encoding="utf-8")
            text = re.sub(r"(?m)^compress/mode=\d+", "compress/mode=0", text)
            sidecar.write_text(text, encoding="utf-8")
    # A quiet sequence for listening outside gameplay; labels live in JSON.
    timeline = []
    pieces = [np.zeros(round(.35 * SR))]
    cursor = .35
    for name, (signal, loop) in sounds.items():
        clip = signal.copy()
        if loop:
            clip = clip[:round(2.25 * SR)]
            clip *= envelope(np.arange(len(clip)) / SR, .10, 1e8, .16)
        timeline.append({"name": name, "start_seconds": round(cursor, 3), "seconds": round(len(clip) / SR, 3)})
        pieces.extend([clip * .80, np.zeros(round(.28 * SR))])
        cursor += len(clip) / SR + .28
    montage = np.concatenate(pieces)
    audition = write(REPORT / "gym_audio_audition.wav", montage)
    data = {"generator": "tools/build_gym_audio.py", "original_procedural_audio": True,
            "seed": 2026102509, "assets": manifest,
            "total_asset_bytes": sum(item["bytes"] for item in manifest),
            "audition": audition, "audition_timeline": timeline}
    (REPORT / "audio_manifest.json").write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"GYM_AUDIO_ASSETS {len(manifest)} files, {data['total_asset_bytes']} bytes; all PCM/DC/clipping/seam checks passed")
    print(f"GYM_AUDIO_AUDITION {REPORT / 'gym_audio_audition.wav'}")


if __name__ == "__main__":
    build()
