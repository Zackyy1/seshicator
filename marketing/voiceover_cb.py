"""Expressive voiceover with Chatterbox, built from breath groups.

For each breath group: render N takes, transcribe each with Whisper, keep the take whose transcript
best matches the text (guards against garbled or skipped words). Join groups with deliberate pauses
(the breaking points), then align every caption line to its words with Whisper word timestamps.

usage: voiceover_cb.py script.json out_dir name [exaggeration] [cfg] [takes] [reference.wav]
"""
import difflib, json, re, sys
import numpy as np, soundfile as sf, torch
from faster_whisper import WhisperModel

LEAD_IN, TAIL = 0.3, 1.6
EDGE_TRIM_DB = -45


def norm_words(text):
    return [w for w in (re.sub(r"[^a-z0-9]", "", t) for t in text.lower().replace("-", " ").split()) if w]


def similarity(a, b):
    return difflib.SequenceMatcher(None, norm_words(a), norm_words(b)).ratio()


def trim(audio, rate):
    """Cut leading/trailing near-silence so pauses between groups are exactly what we choose."""
    threshold = 10 ** (EDGE_TRIM_DB / 20) * max(np.abs(audio).max(), 1e-6)
    loud = np.where(np.abs(audio) > threshold)[0]
    if len(loud) == 0:
        return audio
    pad = int(0.04 * rate)
    return audio[max(loud[0] - pad, 0): loud[-1] + pad]


def load_tts():
    from chatterbox.tts import ChatterboxTTS
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    original_load = torch.load
    torch.load = lambda *a, **k: original_load(*a, **{**k, "map_location": torch.device(device)})
    try:
        return ChatterboxTTS.from_pretrained(device=device)
    except Exception as error:  # MPS support is uneven; CPU always works
        print("mps failed, using cpu:", error)
        torch.load = lambda *a, **k: original_load(*a, **{**k, "map_location": torch.device("cpu")})
        return ChatterboxTTS.from_pretrained(device="cpu")


def best_take(tts, whisper, text, takes, exaggeration, cfg, reference):
    best = None
    for take in range(takes):
        kwargs = {"exaggeration": exaggeration, "cfg_weight": cfg}
        if reference:
            kwargs["audio_prompt_path"] = reference
        audio = trim(tts.generate(text, **kwargs).squeeze(0).cpu().numpy().astype(np.float32), tts.sr)
        heard = " ".join(s.text for s in whisper.transcribe(audio_16k(audio, tts.sr), language="en")[0])
        score = similarity(text, heard)
        print(f"  take {take}: {score:.2f}  {heard.strip()!r}")
        if best is None or score > best[0]:
            best = (score, audio)
        if score >= 0.97:
            break
    return best[1]


def audio_16k(audio, rate):
    from math import gcd
    from scipy.signal import resample_poly
    g = gcd(16000, rate)
    return resample_poly(audio, 16000 // g, rate // g).astype(np.float32)


def align(lines, track, rate, whisper):
    """Map every script word to a Whisper word time (interpolating unmatched ones), then each line
    starts at its first word and ends at its last."""
    segments, _ = whisper.transcribe(audio_16k(track, rate), language="en", word_timestamps=True)
    heard = [(w, word.start, word.end) for s in segments for word in s.words for w in norm_words(word.word)]
    script = [(i, w) for i, line in enumerate(lines) for w in norm_words(line["text"])]
    times = [None] * len(script)
    matcher = difflib.SequenceMatcher(None, [w for _, w in script], [w for w, _, _ in heard], autojunk=False)
    for tag, i1, i2, j1, j2 in matcher.get_opcodes():
        if tag == "equal":
            for k in range(i2 - i1):
                times[i1 + k] = (heard[j1 + k][1], heard[j1 + k][2])
        elif tag == "replace":  # e.g. "forty" heard as "40": spread the script words over the heard span
            start, end, count = heard[j1][1], heard[j2 - 1][2], i2 - i1
            for k in range(count):
                times[i1 + k] = (start + (end - start) * k / count, start + (end - start) * (k + 1) / count)
    known = [k for k, t in enumerate(times) if t]
    for k, t in enumerate(times):
        if t is None:  # interpolate between nearest matched neighbours
            before = max((j for j in known if j < k), default=None)
            after = min((j for j in known if j > k), default=None)
            start = times[before][1] if before is not None else 0.0
            end = times[after][0] if after is not None else len(track) / rate
            times[k] = (start, end)
    print(f"aligned {len(known)}/{len(script)} words directly")
    timeline = []
    for i, line in enumerate(lines):
        spans = [times[k] for k, (li, _) in enumerate(script) if li == i]
        timeline.append({**line, "start": round(spans[0][0], 3), "end": round(spans[-1][1], 3)})
    return timeline


def realign(script_path, out_dir, name):
    script = json.load(open(script_path))
    track, rate = sf.read(f"{out_dir}/voice-{name}.wav", dtype="float32")
    timeline = align(script["lines"], track, rate, WhisperModel("small.en", device="cpu", compute_type="int8"))
    json.dump({"voice": name, "total": round(len(track) / rate, 3), "lines": timeline},
              open(f"{out_dir}/timeline-{name}.json", "w"), indent=1)


def main():
    if sys.argv[1] == "--realign":
        return realign(*sys.argv[2:5])
    script_path, out_dir, name = sys.argv[1:4]
    exaggeration = float(sys.argv[4]) if len(sys.argv) > 4 else 0.7
    cfg = float(sys.argv[5]) if len(sys.argv) > 5 else 0.35
    takes = int(sys.argv[6]) if len(sys.argv) > 6 else 3
    reference = sys.argv[7] if len(sys.argv) > 7 else None
    script = json.load(open(script_path))
    tts, whisper = load_tts(), WhisperModel("small.en", device="cpu", compute_type="int8")
    rate = tts.sr
    parts = [np.zeros(int(LEAD_IN * rate), np.float32)]
    for group in script["groups"]:
        print(group["text"])
        parts.append(best_take(tts, whisper, group["text"], takes, exaggeration, cfg, reference))
        parts.append(np.zeros(int(group["pauseAfter"] * rate), np.float32))
    parts.append(np.zeros(int(TAIL * rate), np.float32))
    track = np.concatenate(parts)
    track = track / max(np.abs(track).max(), 1e-6) * 0.9
    timeline = align(script["lines"], track, rate, whisper)
    sf.write(f"{out_dir}/voice-{name}.wav", track, rate)
    json.dump({"voice": name, "total": round(len(track) / rate, 3), "lines": timeline},
              open(f"{out_dir}/timeline-{name}.json", "w"), indent=1)
    print(name, "total", round(len(track) / rate, 2))


if __name__ == "__main__":
    main()
