"""Renders the status reports ("Ghost is 120 metres ahead") to assets/audio/status/.

Uses Piper (free, offline neural TTS) with the en_GB "cori" voice: British female,
trained on public-domain LibriVox recordings. Must match statusClip in lib/run_math.dart.

    pip install piper-tts
    python -m piper.download_voices en_GB-cori-high --data-dir VOICES
    python tool/status_clips.py VOICES/en_GB-cori-high.onnx

Needs ffmpeg. Run from front-end/ghost_runner.
"""

import os
import subprocess
import sys
import tempfile
import wave

from piper import PiperVoice

OUT = "assets/audio/status"

voice = PiperVoice.load(sys.argv[1])
os.makedirs(OUT, exist_ok=True)
clips = {"level": "Ghost is level with you."}
for metres in [*range(10, 1000, 10), *range(1000, 5001, 100)]:
    for side in ("ahead", "behind"):
        clips[f"{metres}_{side}"] = f"Ghost is {metres} metres {side}."

with tempfile.TemporaryDirectory() as tmp:
    for name, text in clips.items():
        raw = os.path.join(tmp, "raw.wav")
        with wave.open(raw, "wb") as f:
            voice.synthesize_wav(text, f)
        # Trim Piper's silence at both ends so the duck is tight; loud enough to carry over the ghost.
        trim = "silenceremove=start_periods=1:start_threshold=-50dB"
        subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-y", "-i", raw, "-af",
             f"{trim},areverse,{trim},areverse,loudnorm=I=-14:TP=-1,aresample=22050",
             "-ac", "1", "-b:a", "40k", os.path.join(OUT, f"{name}.mp3")],
            check=True,
        )
print(f"{len(clips)} clips in {OUT}")
