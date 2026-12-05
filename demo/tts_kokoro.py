"""Reads text aloud with Kokoro-82M, locally. Usage: tts_kokoro.py VOICE SPEED OUT.wav TEXT"""

import sys
from pathlib import Path

import soundfile
from kokoro_onnx import Kokoro

models = Path(__file__).parent / "models"
voice, speed, out, text = sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4]

kokoro = Kokoro(str(models / "kokoro-v1.0.onnx"), str(models / "voices-v1.0.bin"))
samples, rate = kokoro.create(text, voice=voice, speed=speed, lang="en-us")
soundfile.write(out, samples, rate)
