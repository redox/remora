#!/usr/bin/env python3
"""Compare spelling hints on synthetic audio. --live uses the environment's OpenAI project key."""
import argparse
import array
import concurrent.futures
import io
import itertools
import json
import os
from pathlib import Path
import random
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid
import wave

MODEL = "gpt-transcribe"
BUDGETS = (0, 10, 50, 200)
# The target stays at position five in every nonempty list. Every larger list extends the smaller.
NAMES = ["ClickHouse", "DuckDB", "event stream", "feature flag", "Sorare", "data plane", "Parquet", "WebRTC"]
PREFIXES = "Amber Birch Cedar Delta Ember Fjord Granite Harbor Indigo Juniper Kite Linen Maple Nimbus Onyx".split()
SUFFIXES = "Bridge Cloud Deck Field Forge Grid Lake Lane Lens Path Port Ridge Stack Trail Works".split()
HINTS = NAMES + [a + b for a, b in itertools.product(PREFIXES, SUFFIXES)]
CASES = {
    "brand-en": ("Sorare", "Our fantasy football partner is", "and we just renewed the contract."),
    "brand-fr": ("Sorare", "Je travaillais chez", "avant de rejoindre cette équipe."),
    "ordinary-en": ("so rare", "An outage like that is", "that we have only seen it once."),
    "ordinary-fr": ("ce rare", "Dans", "cas de figure, le délai peut changer."),
    "isolated": (None, "", ""),
}


def samples(directory, voice, text):
    if not text:
        return b""
    path = directory / "utterance.wav"
    subprocess.run(["say", "-v", voice, "-o", str(path), "--data-format=LEI16@16000", text], check=True)
    with wave.open(str(path), "rb") as audio:
        frames = audio.readframes(audio.getnframes())
    # Remove the synthesizer's long edge silence so a spliced name stays inside the sentence.
    pcm = array.array("h", frames)
    audible = [i for i, value in enumerate(pcm) if abs(value) > 120]
    if not audible:
        raise ValueError("Synthetic voice produced no speech")
    return pcm[max(0, audible[0] - 240):audible[-1] + 241].tobytes()


def fixtures(directory):
    result = {}
    for english, french in [("Samantha", "Thomas"), ("Daniel", "Amélie")]:
        homophone = samples(directory, english, "so rare")
        for label, (_, before, after) in CASES.items():
            voice = french if label.endswith("-fr") else english
            middle = samples(directory, french, "ce rare") if label == "ordinary-fr" else homophone
            parts = [samples(directory, voice, before), middle, samples(directory, voice, after)]
            output = io.BytesIO()
            with wave.open(output, "wb") as wav:
                wav.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                wav.writeframes((b"\0\0" * 240).join(filter(None, parts)))
            result[english, label] = output.getvalue()
    return result


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def transcribe(audio, budget, key):
    boundary = uuid.uuid4().hex
    def field(name, value):
        return f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
    body = field("model", MODEL) + b"".join(field("keywords[]", term) for term in HINTS[:budget])
    body += f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="synthetic.wav"\r\nContent-Type: audio/wav\r\n\r\n'.encode()
    body += audio + f"\r\n--{boundary}--\r\n".encode()
    request = urllib.request.Request("https://api.openai.com/v1/audio/transcriptions", data=body,
        headers={"Authorization": "Bearer " + key, "Content-Type": "multipart/form-data; boundary=" + boundary})
    for attempt in range(3):
        try:
            with urllib.request.build_opener(NoRedirect()).open(request, timeout=90) as response:
                return json.load(response)["text"]
        except urllib.error.HTTPError as error:
            if error.code in (429, 502, 503, 504) and attempt < 2:
                time.sleep(2 ** (attempt + 1))
                continue
            try:
                code = json.load(error).get("error", {}).get("code")
            except ValueError:
                code = None
            raise RuntimeError(f"OpenAI returned HTTP {error.code} ({code or 'no error code'})") from None


def run(live):
    with tempfile.TemporaryDirectory() as temporary:
        clips = fixtures(Path(temporary))
    jobs = [(voice, case, budget) for voice, case in clips for budget in BUDGETS]
    random.Random(42).shuffle(jobs)
    if not live:
        print(f"{len(clips)} synthetic clips, {len(jobs)} comparisons ready. No requests sent.")
        return
    key = os.environ.get("OPENAI_API_KEY")
    if not key:
        raise RuntimeError("OPENAI_API_KEY is missing")
    def compare(job):
        voice, case, budget = job
        transcript = transcribe(clips[voice, case], budget, key)
        words = " ".join(re.findall(r"[^\W_]+", transcript.casefold()))
        expected = CASES[case][0]
        brand = " sorare " in f" {words} "
        match = None if expected is None else f" {expected.casefold()} " in f" {words} "
        if case.startswith("ordinary") and brand:
            match = False
        return dict(voice=voice, case=case, hints=budget, correct=match, brand=brand, text=transcript)
    # Confirm access before issuing the rest of the matrix.
    print(json.dumps(compare(jobs.pop()), ensure_ascii=False), flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        for row in pool.map(compare, jobs):
            print(json.dumps(row, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="send 40 synthetic requests to OpenAI")
    try:
        run(parser.parse_args().live)
    except (RuntimeError, OSError, ValueError) as error:
        sys.exit(str(error))
