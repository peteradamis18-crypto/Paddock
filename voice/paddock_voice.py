#!/usr/bin/env python3
"""
Paddock Voice Sidecar (voice/paddock_voice.py)
----------------------------------------------
<550 ms CPU-only Live AI Pit Radio & Cockpit Commander localhost sidecar (127.0.0.1:8198).
Runs cleanly on tools/python/python.exe or system Python 3.10+ with ZERO missing-dependency crashes.

Endpoints:
  GET  /health | /status  -> sidecar readiness, active backends, latency telemetry (never leaks secrets)
  GET  /test_tts          -> dry-run TTS + Pit Radio DSP benchmark (?text=...&play=false&dsp=true&voice=...&speed=...)
  POST /ptt/down          -> arm/capture mic with 300 ms warm pre-roll ring buffer
  POST /ptt/up            -> stop capture, run STT -> OpenRouter LLM + tools -> TTS + Pit Radio DSP
  POST /ptt/toggle        -> toggle PTT state
  POST /ask               -> text shortcut {text, mode?: auto|in_car|commander, speak?: bool}
  POST /proactive         -> proactive callout {text, priority?: normal|urgent} (respects straightSafe + CrewChief meter)
  POST /reset             -> clear 4-turn rolling session memory
"""

from __future__ import annotations

import array
import asyncio
import base64
import collections
import ctypes
import io
import json
import logging
from logging.handlers import RotatingFileHandler
import math
import os
import queue
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Callable, Deque, Dict, List, Optional, Tuple

# ---------------- Optional Accelerated Backends (graceful fallbacks) ----------------
try:
    import httpx  # type: ignore
except Exception:
    httpx = None

try:
    import numpy as np  # type: ignore
except Exception:
    np = None

try:
    from scipy.signal import butter, sosfilt  # type: ignore
except Exception:
    butter = None
    sosfilt = None

try:
    import sounddevice as sd  # type: ignore
except Exception:
    sd = None

try:
    import websockets  # type: ignore
except Exception:
    websockets = None

try:
    import pyttsx3  # type: ignore
except Exception:
    pyttsx3 = None

try:
    import onnxruntime as ort  # type: ignore
except Exception:
    ort = None

try:
    from kokoro_onnx import Kokoro  # type: ignore
except Exception:
    Kokoro = None

try:
    from faster_whisper import WhisperModel  # type: ignore
except Exception:
    WhisperModel = None

try:
    import winsound  # type: ignore
except Exception:
    winsound = None

try:
    import comtypes  # type: ignore
    from pycaw.pycaw import AudioUtilities, IAudioMeterInformation  # type: ignore
    HAS_PYCAW = True
except Exception:
    HAS_PYCAW = False


# ---------------- Paths & Configuration ----------------
VOICE_DIR = Path(__file__).resolve().parent
ROOT_DIR = VOICE_DIR.parent
DASH_DIR = ROOT_DIR / "dash"
MODELS_DIR = VOICE_DIR / "models"
KOKORO_DIR = VOICE_DIR / "kokoro"
VOICE_INI = VOICE_DIR / "voice.ini"
WHISPER_CLI = VOICE_DIR / "whisper" / "whisper-cli.exe"
WHISPER_MODEL = VOICE_DIR / "whisper" / "ggml-base.en.bin"

DEFAULT_KOKORO_VOICE = "bm_george"
DEFAULT_KOKORO_SPEED = 1.08
DEFAULT_TEST_TTS_TEXT = "Box this lap, four tires and eight gallons. Clear air on rejoin."

IRDASH_BASE = os.environ.get("PADDOCK_DASH_URL", "http://127.0.0.1:8199").rstrip("/")
OPENROUTER_URL = "https://openrouter.ai/api/v1/chat/completions"
DEEPGRAM_WS_URL = (
    "wss://api.deepgram.com/v1/listen"
    "?model=nova-3&encoding=linear16&sample_rate=16000&channels=1&smart_format=true&endpointing=300"
)
DEEPGRAM_HTTP_URL = "https://api.deepgram.com/v1/listen?model=nova-3&smart_format=true"
CARTESIA_TTS_URL = "https://api.cartesia.ai/tts/bytes"

SAMPLE_RATE = 16000
CHANNELS = 1
SAMPLE_WIDTH = 2  # int16 PCM
PREROLL_MS = 300
MAX_PTT_SEC = 12.0


def _setup_logger() -> logging.Logger:
    logger = logging.getLogger("paddock_voice")
    if logger.handlers:
        return logger
    logger.setLevel(logging.INFO)
    logger.propagate = False
    try:
        handler = RotatingFileHandler(
            str(VOICE_DIR / "paddock_voice.log"),
            maxBytes=2 * 1024 * 1024,
            backupCount=3,
            encoding="utf-8",
        )
        handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
        logger.addHandler(handler)
    except Exception:
        logger.addHandler(logging.NullHandler())
    return logger


LOG = _setup_logger()


def _read_key_file(path: Path) -> str:
    try:
        if path.is_file():
            return path.read_text(encoding="utf-8", errors="ignore").strip()
    except Exception:
        pass
    return ""


def get_preferred_mic() -> str:
    """Reads mic= from dash/irdash.ini when present (UTF-8 safe)."""
    ini = DASH_DIR / "irdash.ini"
    try:
        if ini.is_file():
            for raw in ini.read_text(encoding="utf-8", errors="replace").splitlines():
                line = raw.strip()
                if not line or line.startswith(";") or line.startswith("#"):
                    continue
                if "=" in line:
                    k, v = line.split("=", 1)
                    if k.strip().lower() == "mic":
                        return v.strip()
    except Exception:
        pass
    return ""


def _infer_kokoro_lang(voice_name: str) -> str:
    v = (voice_name or "").strip().lower()
    if v.startswith(("bf_", "bm_")):
        return "en-gb"
    if v.startswith(("af_", "am_")):
        return "en-us"
    return "en-gb"


def read_voice_config() -> Dict[str, Any]:
    """Reads Kokoro voice settings from voice/voice.ini with env overrides."""
    cfg: Dict[str, str] = {}
    try:
        if VOICE_INI.is_file():
            for raw in VOICE_INI.read_text(encoding="utf-8", errors="replace").splitlines():
                line = raw.strip()
                if not line or line.startswith(";") or line.startswith("#") or line.startswith("["):
                    continue
                if "=" in line:
                    k, v = line.split("=", 1)
                    cfg[k.strip().lower()] = v.strip().strip('"').strip("'")
    except Exception:
        pass

    voice = (
        os.environ.get("PADDOCK_VOICE_NAME", "").strip()
        or cfg.get("voice")
        or cfg.get("voice_name")
        or cfg.get("kokoro_voice")
        or DEFAULT_KOKORO_VOICE
    )
    raw_speed = (
        os.environ.get("PADDOCK_VOICE_SPEED", "").strip()
        or cfg.get("speed")
        or cfg.get("kokoro_speed")
        or str(DEFAULT_KOKORO_SPEED)
    )
    try:
        speed = float(raw_speed)
    except Exception:
        speed = DEFAULT_KOKORO_SPEED
    speed = max(0.7, min(1.5, speed))

    lang = (
        os.environ.get("PADDOCK_VOICE_LANG", "").strip()
        or cfg.get("lang")
        or cfg.get("kokoro_lang")
        or _infer_kokoro_lang(voice)
    )
    return {"voice": voice, "speed": speed, "lang": lang}


def discover_kokoro_files() -> Tuple[Optional[Path], Optional[Path]]:
    """Auto-detects voice/models/kokoro-v1.0*.onnx + voices-v1.0.bin (also checks legacy voice/kokoro/)."""
    search_dirs = [MODELS_DIR, KOKORO_DIR]
    voices_candidates = [d / "voices-v1.0.bin" for d in search_dirs]
    fallback_voices = next((p for p in voices_candidates if p.is_file()), None)

    for d in search_dirs:
        if not d.is_dir():
            continue
        voices_path = d / "voices-v1.0.bin"
        if not voices_path.is_file():
            voices_path = fallback_voices
        if voices_path is None or not voices_path.is_file():
            continue

        preferred = [
            d / "kokoro-v1.0.int8.onnx",
            d / "kokoro-v1.0.onnx",
            d / "kokoro-v1.0.fp16.onnx",
        ]
        for m in preferred:
            if m.is_file():
                return m, voices_path

        globs = sorted(d.glob("kokoro-v1.0*.onnx"))
        if globs:
            # Prefer int8 variants first for lowest CPU latency
            globs.sort(key=lambda p: (0 if "int8" in p.name.lower() else 1, p.name.lower()))
            return globs[0], voices_path

    return None, None


def is_bluetooth_hfp_name(name: str) -> bool:
    low = (name or "").lower()
    for tok in ("airpods", "bluetooth", "hands-free", "hands free", "bth", "headset", "buds", "wh-1000", "bose", "jabra"):
        if tok in low:
            return True
    return False


def get_openrouter_key() -> str:
    env_k = os.environ.get("OPENROUTER_API_KEY", "").strip()
    if len(env_k) >= 16:
        return env_k
    fk = _read_key_file(DASH_DIR / "voice.key")
    if fk.startswith("sk-or-") or len(fk) >= 20:
        return fk
    return ""


def get_deepgram_key() -> str:
    env_k = os.environ.get("DEEPGRAM_API_KEY", "").strip()
    if len(env_k) >= 16:
        return env_k
    return _read_key_file(DASH_DIR / "deepgram.key")


def get_cartesia_key() -> str:
    env_k = os.environ.get("CARTESIA_API_KEY", "").strip()
    if len(env_k) >= 16:
        return env_k
    return _read_key_file(DASH_DIR / "cartesia.key")


def find_ffmpeg() -> Optional[str]:
    for cand in [
        ROOT_DIR / "vault" / "bin" / "ffmpeg.exe",
        DASH_DIR / "ffmpeg.exe",
        ROOT_DIR / "tools" / "ffmpeg.exe",
        ROOT_DIR / "tools" / "ffmpeg" / "bin" / "ffmpeg.exe",
    ]:
        if cand.is_file():
            return str(cand)
    return shutil.which("ffmpeg")


# ---------------- HTTP Client with Connection Pooling ----------------
class HttpPool:
    def __init__(self) -> None:
        self._client = (
            httpx.Client(timeout=10.0, limits=httpx.Limits(max_connections=12, max_keepalive_connections=6))
            if httpx is not None
            else None
        )

    def get_json(self, url: str, timeout: float = 2.0, headers: Optional[Dict[str, str]] = None) -> Dict[str, Any]:
        hdrs = dict(headers or {})
        try:
            if self._client is not None:
                r = self._client.get(url, headers=hdrs, timeout=timeout)
                if r.status_code >= 400:
                    return {"ok": False, "status": r.status_code, "error": r.text[:200]}
                try:
                    return r.json()
                except Exception:
                    return {"ok": True, "text": r.text}
            req = urllib.request.Request(url, headers=hdrs, method="GET")
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read().decode("utf-8", errors="replace")
                try:
                    return json.loads(raw)
                except Exception:
                    return {"ok": True, "text": raw}
        except Exception as ex:
            return {"ok": False, "error": str(ex)}

    def post_json(
        self, url: str, payload: Dict[str, Any], timeout: float = 10.0, headers: Optional[Dict[str, str]] = None
    ) -> Tuple[int, Dict[str, Any]]:
        hdrs = {"Content-Type": "application/json"}
        if headers:
            hdrs.update(headers)
        if self._client is not None:
            r = self._client.post(url, json=payload, headers=hdrs, timeout=timeout)
            try:
                data = r.json()
            except Exception:
                data = {"text": r.text[:400]}
            return r.status_code, data
        body = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(url, data=body, headers=hdrs, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read().decode("utf-8", errors="replace")
                try:
                    return resp.status, json.loads(raw)
                except Exception:
                    return resp.status, {"text": raw}
        except urllib.error.HTTPError as he:
            raw = he.read().decode("utf-8", errors="replace")
            try:
                return he.code, json.loads(raw)
            except Exception:
                return he.code, {"error": raw[:300]}

    def post_bytes(
        self, url: str, body: bytes, content_type: str, timeout: float = 10.0, headers: Optional[Dict[str, str]] = None
    ) -> Tuple[int, bytes]:
        hdrs = {"Content-Type": content_type}
        if headers:
            hdrs.update(headers)
        if self._client is not None:
            r = self._client.post(url, content=body, headers=hdrs, timeout=timeout)
            return r.status_code, r.content
        req = urllib.request.Request(url, data=body, headers=hdrs, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as he:
            return he.code, he.read()


HTTP = HttpPool()


# ---------------- PCM / WAV & Pit Radio DSP (300-3400 Hz Bandpass + Squelch Chirp) ----------------
def pcm16_to_wav(pcm: bytes, sample_rate: int = SAMPLE_RATE) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm)
    return buf.getvalue()


def wav_to_pcm16(wav_bytes: bytes) -> Tuple[bytes, int]:
    with wave.open(io.BytesIO(wav_bytes), "rb") as wf:
        sr = wf.getframerate()
        ch = wf.getnchannels()
        sw = wf.getsampwidth()
        frames = wf.readframes(wf.getnframes())
    if sw != 2:
        return frames, sr
    if ch == 2:
        samples = array.array("h")
        samples.frombytes(frames)
        mono = array.array("h", ((samples[i] + samples[i + 1]) // 2 for i in range(0, len(samples) - 1, 2)))
        return mono.tobytes(), sr
    return frames, sr


def _make_squelch_chirp(sample_rate: int, opening: bool = True) -> array.array:
    """Pure-Python fallback 25 ms motorsport pit-radio PTT squelch click."""
    dur = 0.025
    n = max(1, int(round(sample_rate * dur)))
    out = array.array("h")
    f0, f1 = (1180.0, 1680.0) if opening else (1360.0, 900.0)
    amp = 0.12 if opening else 0.08
    for i in range(n):
        t = i / float(sample_rate)
        frac = i / float(n)
        env = math.sin(math.pi * frac)
        freq = f0 + (f1 - f0) * frac
        val = amp * env * math.sin(2.0 * math.pi * freq * t)
        out.append(max(-32767, min(32767, int(val * 32767.0))))
    return out


_BANDPASS_SOS_CACHE: Dict[int, Any] = {}
_SQUELCH_CLICK_CACHE: Dict[Tuple[int, bool], Any] = {}
_DSP_VECTORIZED = (np is not None and butter is not None and sosfilt is not None)


def _get_bandpass_sos(sample_rate: int) -> Any:
    sos = _BANDPASS_SOS_CACHE.get(sample_rate)
    if sos is None:
        nyq = sample_rate * 0.5
        low = min(0.95, max(0.01, 300.0 / nyq))
        high = min(0.98, max(low + 0.05, 3400.0 / nyq))
        sos = butter(4, [low, high], btype="bandpass", output="sos")
        _BANDPASS_SOS_CACHE[sample_rate] = sos
    return sos


def _get_squelch_click_np(sample_rate: int, opening: bool = True) -> Any:
    """Pre-computed vectorized 25 ms FIA intercom PTT squelch open/close click."""
    key = (sample_rate, opening)
    cached = _SQUELCH_CLICK_CACHE.get(key)
    if cached is not None:
        return cached
    n = max(1, int(round(sample_rate * 0.025)))
    t = np.arange(n, dtype=np.float32) / float(sample_rate)
    frac = np.linspace(0.0, 1.0, n, dtype=np.float32)
    env = np.sin(np.pi * frac).astype(np.float32)
    if opening:
        f0, f1, tone_amp, noise_amp, seed = 1150.0, 1650.0, 0.095, 0.055, 1337
    else:
        f0, f1, tone_amp, noise_amp, seed = 1350.0, 900.0, 0.065, 0.045, 7331
    # Phase-continuous linear chirp + subtle band-limited intercom squelch burst
    phase = 2.0 * np.pi * (f0 * t + 0.5 * (f1 - f0) * (t * t) / max(0.001, n / float(sample_rate)))
    tone = tone_amp * env * np.sin(phase)
    rng = np.random.default_rng(seed)
    burst = rng.standard_normal(n).astype(np.float32)
    burst = sosfilt(_get_bandpass_sos(sample_rate), burst).astype(np.float32, copy=False)
    b_peak = float(np.max(np.abs(burst)))
    if b_peak > 1e-6:
        burst = burst * (noise_amp / b_peak) * env
    sig = np.clip((tone + burst) * 32767.0, -32767.0, 32767.0).astype(np.int16)
    _SQUELCH_CLICK_CACHE[key] = sig
    return sig


def _biquad_coeffs(filter_type: str, fc: float, fs: float, q: float = 0.7071) -> Tuple[float, float, float, float, float]:
    w0 = 2.0 * math.pi * fc / float(fs)
    c = math.cos(w0)
    s = math.sin(w0)
    alpha = s / (2.0 * q)
    if filter_type == "hp":
        b0 = (1.0 + c) / 2.0
        b1 = -(1.0 + c)
        b2 = (1.0 + c) / 2.0
    else:  # lp
        b0 = (1.0 - c) / 2.0
        b1 = 1.0 - c
        b2 = (1.0 - c) / 2.0
    a0 = 1.0 + alpha
    a1 = -2.0 * c
    a2 = 1.0 - alpha
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def _apply_biquad_py(samples: List[float], coeffs: Tuple[float, float, float, float, float]) -> List[float]:
    b0, b1, b2, a1, a2 = coeffs
    x1 = x2 = y1 = y2 = 0.0
    out = [0.0] * len(samples)
    for i, x0 in enumerate(samples):
        y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        out[i] = y0
        x2, x1 = x1, x0
        y2, y1 = y1, y0
    return out


def apply_pit_radio_dsp(pcm_bytes: bytes, sample_rate: int = SAMPLE_RATE) -> bytes:
    """
    FIA Pit-Radio Intercom DSP chain:
      1. 300-3400 Hz 4th-order Butterworth bandpass filter
      2. RMS-aware soft overdrive compression (tanh saturation)
      3. Peak normalization to -1.1 dBFS (0.88 full scale)
      4. Subtle 25 ms PTT squelch open/close clicks
    Runs fully vectorized (<5 ms) via numpy/scipy when installed, with pure-Python fallback.
    """
    if not pcm_bytes:
        return pcm_bytes

    if _DSP_VECTORIZED:
        x = np.frombuffer(pcm_bytes, dtype=np.int16).astype(np.float32) * (1.0 / 32768.0)
        if x.size == 0:
            return pcm_bytes
        sos = _get_bandpass_sos(sample_rate)
        y = sosfilt(sos, x).astype(np.float32, copy=False)
        # Soft overdrive compression so pit-radio callouts cut cleanly through engine audio
        rms = float(np.sqrt(np.mean(y * y)))
        if rms > 1e-5:
            drive = min(3.2, max(1.35, 0.24 / rms))
            y = np.tanh(y * drive)
        # Peak normalization
        peak = float(np.max(np.abs(y)))
        if peak > 1e-5:
            y = y * (0.88 / peak)
        speech_i16 = np.clip(y * 32767.0, -32767.0, 32767.0).astype(np.int16)
        open_click = _get_squelch_click_np(sample_rate, opening=True)
        close_click = _get_squelch_click_np(sample_rate, opening=False)
        gap = np.zeros(max(1, int(round(sample_rate * 0.012))), dtype=np.int16)
        return np.concatenate((open_click, gap, speech_i16, gap, close_click)).tobytes()

    # Pure-Python fallback (zero numpy/scipy dependency)
    open_chirp = _make_squelch_chirp(sample_rate, opening=True)
    close_chirp = _make_squelch_chirp(sample_rate, opening=False)
    gap = array.array("h", [0] * max(1, int(round(sample_rate * 0.012))))
    arr = array.array("h")
    arr.frombytes(pcm_bytes)
    floats = [v / 32768.0 for v in arr]
    hp = _biquad_coeffs("hp", 300.0, sample_rate)
    lp = _biquad_coeffs("lp", min(3400.0, sample_rate * 0.45), sample_rate)
    floats = _apply_biquad_py(_apply_biquad_py(floats, hp), lp)
    out = array.array("h", open_chirp)
    out.extend(gap)
    for v in floats:
        c = math.tanh(v * 1.45) * 0.88
        out.append(max(-32767, min(32767, int(c * 32767.0))))
    out.extend(gap)
    out.extend(close_chirp)
    return out.tobytes()


# ---------------- CrewChief WASAPI Audio Session Meter ----------------
def is_crewchief_speaking(threshold: float = 0.02) -> bool:
    """Checks Windows WASAPI per-session peak meter so Pit Radio never talks over CrewChief."""
    if not HAS_PYCAW:
        return False
    co_init_ok = False
    try:
        try:
            comtypes.CoInitialize()
            co_init_ok = True
        except OSError:
            # COM already initialized on this thread (e.g. RPC_E_CHANGED_MODE)
            co_init_ok = False
        sessions = AudioUtilities.GetAllSessions()
        for sess in sessions:
            proc = getattr(sess, "Process", None)
            if proc is None:
                continue
            try:
                name = (proc.name() or "").lower()
            except Exception:
                continue
            if "crewchief" not in name:
                continue
            meter = sess._ctl.QueryInterface(IAudioMeterInformation)
            peak = float(meter.GetPeakValue())
            if peak > threshold:
                return True
    except Exception:
        return False
    finally:
        if co_init_ok:
            try:
                comtypes.CoUninitialize()
            except Exception:
                pass
    return False


# ---------------- Persistent Warm Mic Capture (300 ms Pre-Roll + Auto-Reconnect) ----------------
class WarmMicCapture:
    """
    Keeps microphone warm with a 300 ms pre-roll ring buffer and auto-recovers headset reconnects.
    Backend priority:
      1. sounddevice persistent InputStream (lowest latency, true 300 ms ring buffer)
      2. ffmpeg DirectShow capture (fallback when sounddevice isn't installed)
      3. none (sidecar still runs cleanly for /ask, /proactive, /status)
    """

    def __init__(self, sample_rate: int = SAMPLE_RATE, preroll_ms: int = PREROLL_MS) -> None:
        self.sample_rate = sample_rate
        self.block_samples = 320  # 20 ms chunks at 16 kHz
        self.preroll_chunks = max(1, int(math.ceil(preroll_ms / 20.0)))
        self._lock = threading.Lock()
        self._ring: Deque[bytes] = collections.deque(maxlen=self.preroll_chunks)
        self._capturing = False
        self._capture_buf: List[bytes] = []
        self._stream_listeners: List[queue.Queue] = []
        self._stream = None
        self._ffmpeg_proc: Optional[subprocess.Popen] = None
        self._ffmpeg_wav: Optional[Path] = None
        self._ffmpeg_exe = find_ffmpeg()
        self._stop_ev = threading.Event()
        self._last_audio_ts = 0.0
        self._sd_device_idx: Optional[int] = None
        self._sd_device_name: str = ""
        self._on_demand_bt: bool = False
        self.backend = "none"
        self.last_error = ""

        if sd is not None:
            self.backend = "sounddevice"
            self._resolve_sd_device()
            if not self._on_demand_bt:
                self._open_sounddevice()
                self._watchdog = threading.Thread(target=self._sd_watchdog, name="MicWatchdog", daemon=True)
                self._watchdog.start()
            else:
                LOG.info("mic: Bluetooth HFP device '%s' detected -> using on-demand PTT capture", self._sd_device_name)
        elif self._ffmpeg_exe:
            self.backend = "ffmpeg"
        else:
            self.backend = "none"

    def _resolve_sd_device(self) -> None:
        if sd is None:
            return
        want = get_preferred_mic()
        self._sd_device_idx = None
        self._sd_device_name = ""
        try:
            devs = sd.query_devices()
            if want:
                wlow = want.lower()
                for idx, d in enumerate(devs):
                    if d.get("max_input_channels", 0) <= 0:
                        continue
                    nm = str(d.get("name", ""))
                    if nm.lower() == wlow or wlow in nm.lower() or nm.lower() in wlow:
                        self._sd_device_idx = idx
                        self._sd_device_name = nm
                        break
            if self._sd_device_idx is None:
                default_in = sd.default.device[0] if isinstance(sd.default.device, (list, tuple)) else sd.default.device
                if default_in is not None and default_in >= 0 and default_in < len(devs):
                    self._sd_device_idx = int(default_in)
                    self._sd_device_name = str(devs[default_in].get("name", ""))
        except Exception as ex:
            LOG.warning("mic: sounddevice query failed: %s", ex)
        self._on_demand_bt = is_bluetooth_hfp_name(self._sd_device_name or want)

    def _open_sounddevice(self) -> bool:
        if sd is None:
            return False
        try:
            self._close_sounddevice()

            def _cb(indata, frames, time_info, status) -> None:
                chunk = bytes(indata)
                now = time.monotonic()
                with self._lock:
                    self._last_audio_ts = now
                    self._ring.append(chunk)
                    if self._capturing:
                        self._capture_buf.append(chunk)
                        for q in list(self._stream_listeners):
                            try:
                                q.put_nowait(chunk)
                            except Exception:
                                pass

            kwargs: Dict[str, Any] = {
                "samplerate": self.sample_rate,
                "channels": CHANNELS,
                "dtype": "int16",
                "blocksize": self.block_samples,
                "callback": _cb,
            }
            if self._sd_device_idx is not None:
                kwargs["device"] = self._sd_device_idx
            self._stream = sd.RawInputStream(**kwargs)
            self._stream.start()
            self._last_audio_ts = time.monotonic()
            self.last_error = ""
            return True
        except Exception as ex:
            self.last_error = f"sounddevice open failed: {ex}"
            LOG.warning("mic: %s", self.last_error)
            self._stream = None
            return False

    def _close_sounddevice(self) -> None:
        if self._stream is not None:
            try:
                self._stream.stop()
                self._stream.close()
            except Exception:
                pass
            self._stream = None

    def _sd_watchdog(self) -> None:
        """Auto-recovers headset/USB mic disconnects without restarting the sidecar."""
        while not self._stop_ev.is_set():
            time.sleep(2.5)
            if sd is None or self._on_demand_bt:
                return
            dead = self._stream is None
            if not dead:
                try:
                    if not self._stream.active or (time.monotonic() - self._last_audio_ts) > 6.0:
                        dead = True
                except Exception:
                    dead = True
            if dead:
                try:
                    sd._terminate()
                    sd._initialize()
                except Exception:
                    pass
                self._resolve_sd_device()
                if not self._on_demand_bt:
                    self._open_sounddevice()

    def _discover_dshow_mic(self) -> Optional[str]:
        if not self._ffmpeg_exe:
            return None
        try:
            proc = subprocess.run(
                [self._ffmpeg_exe, "-list_devices", "true", "-f", "dshow", "-i", "dummy"],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=3.0,
                creationflags=0x08000000 if os.name == "nt" else 0,
            )
            stderr = proc.stderr or ""
            audio_devs: List[str] = []
            in_audio = False
            for line in stderr.splitlines():
                if "DirectShow audio devices" in line:
                    in_audio = True
                    continue
                if "DirectShow video devices" in line:
                    in_audio = False
                    continue
                if "Alternative name" in line:
                    continue
                if '"' in line:
                    first = line.find('"')
                    second = line.find('"', first + 1)
                    if second > first:
                        name = line[first + 1 : second].strip()
                        tail = line[second + 1 :].strip()
                        is_aud = ("(audio)" in tail.lower()) if tail else in_audio
                        if is_aud and name and not name.lower().startswith("@device") and name not in audio_devs:
                            audio_devs.append(name)
            if not audio_devs:
                return None
            want = get_preferred_mic()
            if want:
                wlow = want.lower()
                for d in audio_devs:
                    if d == want or d.lower() == wlow:
                        return d
                for d in audio_devs:
                    if wlow in d.lower() or d.lower() in wlow:
                        return d
            return audio_devs[0]
        except Exception as ex:
            LOG.warning("mic: dshow discovery failed: %s", ex)
        return None

    def start_ptt(self, stream_queue: Optional[queue.Queue] = None) -> bool:
        with self._lock:
            if self._capturing:
                return True
            self._capturing = True
            self._capture_buf = [] if self._on_demand_bt else list(self._ring)  # 300 ms pre-roll for wired mics
            self._stream_listeners = []
            if stream_queue is not None:
                for ch in self._capture_buf:
                    try:
                        stream_queue.put_nowait(ch)
                    except Exception:
                        pass
                self._stream_listeners.append(stream_queue)

        if self.backend == "sounddevice":
            if self._stream is None:
                self._resolve_sd_device()
                self._open_sounddevice()
            return self._stream is not None

        if self.backend == "ffmpeg" and self._ffmpeg_exe:
            mic = self._discover_dshow_mic()
            if not mic:
                self.last_error = "No DirectShow audio input device found."
                return False
            tmp = Path(tempfile.gettempdir()) / f"paddock-ptt-{int(time.time() * 1000)}.wav"
            self._ffmpeg_wav = tmp
            cmd = [
                self._ffmpeg_exe,
                "-y",
                "-f",
                "dshow",
                "-i",
                f"audio={mic}",
                "-ac",
                "1",
                "-ar",
                str(self.sample_rate),
                "-c:a",
                "pcm_s16le",
                "-t",
                str(int(MAX_PTT_SEC)),
                str(tmp),
            ]
            try:
                self._ffmpeg_proc = subprocess.Popen(
                    cmd,
                    stdin=subprocess.PIPE,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    creationflags=0x08000000 if os.name == "nt" else 0,
                )
                return True
            except Exception as ex:
                self.last_error = f"ffmpeg mic start failed: {ex}"
                LOG.warning("mic: %s", self.last_error)
                return False
        return False

    def stop_ptt(self) -> bytes:
        with self._lock:
            was_capturing = self._capturing
            self._capturing = False
            chunks = list(self._capture_buf)
            self._capture_buf = []
            for q in self._stream_listeners:
                try:
                    q.put_nowait(None)  # EOF sentinel for streaming STT
                except Exception:
                    pass
            self._stream_listeners = []

        if self.backend == "sounddevice":
            if self._on_demand_bt:
                # Release Bluetooth HFP immediately so Windows restores A2DP stereo game audio
                self._close_sounddevice()
            return b"".join(chunks)

        if self.backend == "ffmpeg" and self._ffmpeg_proc is not None:
            proc = self._ffmpeg_proc
            self._ffmpeg_proc = None
            try:
                if proc.stdin:
                    proc.stdin.write(b"q\n")
                    proc.stdin.flush()
                proc.wait(timeout=1.5)
            except Exception:
                try:
                    proc.terminate()
                except Exception:
                    pass
            wav_path = self._ffmpeg_wav
            self._ffmpeg_wav = None
            if wav_path and wav_path.is_file():
                try:
                    raw = wav_path.read_bytes()
                    wav_path.unlink(missing_ok=True)
                    pcm, _ = wav_to_pcm16(raw)
                    return pcm
                except Exception:
                    pass
        return b"" if not was_capturing else b"".join(chunks)

    @property
    def is_capturing(self) -> bool:
        with self._lock:
            return self._capturing


# ---------------- Streaming STT (Deepgram Nova-3 WS -> OpenRouter Audio -> Local Whisper) ----------------
class SttEngine:
    def __init__(self) -> None:
        self._fw_model = None

    def active_backend(self) -> str:
        if get_deepgram_key():
            return "deepgram-nova3-ws" if websockets is not None else "deepgram-nova3-http"
        if get_openrouter_key():
            return "openrouter-audio"
        if WhisperModel is not None:
            return "faster-whisper"
        if WHISPER_CLI.is_file() and WHISPER_MODEL.is_file():
            return "whisper.cpp"
        return "none"

    def start_deepgram_stream(self, audio_q: queue.Queue) -> Optional[Dict[str, Any]]:
        dg_key = get_deepgram_key()
        if not dg_key or websockets is None:
            return None
        state: Dict[str, Any] = {"transcript": "", "done": threading.Event(), "error": ""}

        async def _run() -> None:
            finals: List[str] = []
            interim = ""
            try:
                hdrs = {"Authorization": f"Token {dg_key}"}
                async with websockets.connect(DEEPGRAM_WS_URL, additional_headers=hdrs, open_timeout=4.0) as ws:
                    async def _sender() -> None:
                        loop = asyncio.get_running_loop()
                        while True:
                            chunk = await loop.run_in_executor(None, audio_q.get)
                            if chunk is None:
                                await ws.send(json.dumps({"type": "Finalize"}))
                                await ws.send(json.dumps({"type": "CloseStream"}))
                                break
                            await ws.send(chunk)

                    async def _receiver() -> None:
                        nonlocal interim
                        async for msg in ws:
                            try:
                                data = json.loads(msg)
                            except Exception:
                                continue
                            ch = data.get("channel", {})
                            alts = ch.get("alternatives", [])
                            if alts:
                                txt = (alts[0].get("transcript") or "").strip()
                                if txt:
                                    if data.get("is_final"):
                                        finals.append(txt)
                                        interim = ""
                                    else:
                                        interim = txt

                    await asyncio.gather(_sender(), _receiver())
            except Exception as ex:
                state["error"] = str(ex)
            finally:
                state["transcript"] = " ".join(finals + ([interim] if interim else [])).strip()
                state["done"].set()

        th = threading.Thread(target=lambda: asyncio.run(_run()), name="DeepgramWS", daemon=True)
        th.start()
        return state

    def transcribe(self, pcm_bytes: bytes, dg_stream: Optional[Dict[str, Any]] = None) -> Tuple[str, str]:
        """Returns (transcript, backend_used)."""
        if dg_stream is not None:
            dg_stream["done"].wait(timeout=3.5)
            txt = (dg_stream.get("transcript") or "").strip()
            if txt:
                return txt, "deepgram-nova3-ws"

        if not pcm_bytes or len(pcm_bytes) < 1600:
            return "", "empty"

        wav_bytes = pcm16_to_wav(pcm_bytes, SAMPLE_RATE)

        # Tier 1b: Deepgram Nova-3 REST fallback
        dg_key = get_deepgram_key()
        if dg_key:
            code, body = HTTP.post_bytes(
                DEEPGRAM_HTTP_URL,
                wav_bytes,
                "audio/wav",
                timeout=6.0,
                headers={"Authorization": f"Token {dg_key}"},
            )
            if code == 200:
                try:
                    js = json.loads(body.decode("utf-8", errors="replace"))
                    txt = js["results"]["channels"][0]["alternatives"][0]["transcript"].strip()
                    if txt:
                        return txt, "deepgram-nova3-http"
                except Exception:
                    pass

        # Tier 2: OpenRouter audio transcription (Gemini 2.5 Flash audio input)
        or_key = get_openrouter_key()
        if or_key:
            b64 = base64.b64encode(wav_bytes).decode("ascii")
            payload = {
                "model": "google/gemini-2.5-flash",
                "provider": {"sort": "latency"},
                "reasoning": {"effort": "none"},
                "temperature": 0.0,
                "max_tokens": 80,
                "messages": [
                    {
                        "role": "user",
                        "content": [
                            {"type": "text", "text": "Transcribe this motorsport radio message verbatim. Output ONLY the words spoken."},
                            {"type": "input_audio", "input_audio": {"data": b64, "format": "wav"}},
                        ],
                    }
                ],
            }
            code, js = HTTP.post_json(
                OPENROUTER_URL,
                payload,
                timeout=8.0,
                headers={"Authorization": f"Bearer {or_key}", "HTTP-Referer": "http://localhost:8199", "X-Title": "Paddock Voice"},
            )
            if code == 200:
                try:
                    txt = js["choices"][0]["message"]["content"].strip()
                    if txt:
                        return txt, "openrouter-audio"
                except Exception:
                    pass

        # Tier 3a: Local faster-whisper
        if WhisperModel is not None:
            try:
                if self._fw_model is None:
                    self._fw_model = WhisperModel("tiny.en", device="cpu", compute_type="int8")
                with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
                    tf.write(wav_bytes)
                    tpath = tf.name
                try:
                    segs, _ = self._fw_model.transcribe(tpath, beam_size=1)
                    txt = " ".join(s.text.strip() for s in segs).strip()
                    if txt:
                        return txt, "faster-whisper"
                finally:
                    try:
                        os.unlink(tpath)
                    except Exception:
                        pass
            except Exception:
                pass

        # Tier 3b: Local whisper.cpp CLI
        if WHISPER_CLI.is_file() and WHISPER_MODEL.is_file():
            with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
                tf.write(wav_bytes)
                tpath = tf.name
            try:
                proc = subprocess.run(
                    [str(WHISPER_CLI), "-m", str(WHISPER_MODEL), "-f", tpath, "-nt", "-np"],
                    capture_output=True,
                    text=True,
                    timeout=8.0,
                    creationflags=0x08000000 if os.name == "nt" else 0,
                )
                txt = (proc.stdout or "").strip()
                if txt:
                    return txt, "whisper.cpp"
            except Exception:
                pass
            finally:
                try:
                    os.unlink(tpath)
                except Exception:
                    pass

        return "", "none"


# ---------------- Tiered TTS (Cartesia Sonic-3 -> Kokoro-82M ONNX -> Windows SAPI) ----------------
class TtsEngine:
    def __init__(self) -> None:
        self._kokoro = None
        self._kokoro_voices: List[str] = []
        self._kokoro_model_path: Optional[Path] = None
        self._kokoro_voices_path: Optional[Path] = None
        self._kokoro_loading: bool = False
        self._kokoro_load_ms: float = 0.0
        self._kokoro_error: str = ""
        self._kokoro_ready_ev = threading.Event()
        self._kokoro_infer_lock = threading.Lock()
        self._play_lock = threading.Lock()
        self._start_kokoro_warmup()

    def _start_kokoro_warmup(self) -> None:
        if Kokoro is None or np is None:
            self._kokoro_ready_ev.set()
            return
        model_path, voices_path = discover_kokoro_files()
        if model_path is None or voices_path is None:
            self._kokoro_ready_ev.set()
            return
        self._kokoro_model_path = model_path
        self._kokoro_voices_path = voices_path
        self._kokoro_loading = True
        th = threading.Thread(target=self._warm_load_kokoro, name="KokoroWarmLoad", daemon=True)
        th.start()

    def _resolve_voice(self, requested: str, available: List[str]) -> str:
        if not available:
            return requested
        if requested in available:
            return requested
        for fallback in ("bm_george", "bm_daniel", "bm_lewis", "am_michael"):
            if fallback in available:
                return fallback
        return available[0]

    def _warm_load_kokoro(self) -> None:
        t0 = time.perf_counter()
        try:
            assert self._kokoro_model_path is not None and self._kokoro_voices_path is not None
            model_str = str(self._kokoro_model_path)
            voices_str = str(self._kokoro_voices_path)

            kokoro_inst = None
            if ort is not None and hasattr(Kokoro, "from_session"):
                try:
                    so = ort.SessionOptions()
                    so.intra_op_num_threads = min(8, max(2, (os.cpu_count() or 4) // 2))
                    so.inter_op_num_threads = 1
                    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
                    sess = ort.InferenceSession(model_str, sess_options=so, providers=["CPUExecutionProvider"])
                    kokoro_inst = Kokoro.from_session(sess, voices_str)
                except Exception as ex:
                    LOG.warning("tts: ORT tuned session init fell back to default Kokoro(): %s", ex)
                    kokoro_inst = None
            if kokoro_inst is None:
                kokoro_inst = Kokoro(model_str, voices_str)

            avail: List[str] = []
            try:
                avail = list(kokoro_inst.get_voices())
            except Exception:
                avail = []

            cfg = read_voice_config()
            warm_voice = self._resolve_voice(str(cfg["voice"]), avail)
            warm_speed = float(cfg["speed"])
            warm_lang = str(cfg["lang"]) if warm_voice == cfg["voice"] else _infer_kokoro_lang(warm_voice)

            # Silent warmup pass so ONNX Runtime arenas & espeak-ng are hot before the first radio callout
            with self._kokoro_infer_lock:
                _, sr = kokoro_inst.create("Copy.", voice=warm_voice, speed=warm_speed, lang=warm_lang)
            if _DSP_VECTORIZED:
                _get_bandpass_sos(int(sr))
                _get_squelch_click_np(int(sr), opening=True)
                _get_squelch_click_np(int(sr), opening=False)

            self._kokoro_voices = avail
            self._kokoro = kokoro_inst
            self._kokoro_load_ms = round((time.perf_counter() - t0) * 1000.0, 1)
            self._kokoro_error = ""
            LOG.info(
                "tts: Kokoro-82M warm-loaded in %.1f ms (model=%s voice=%s speed=%.2f)",
                self._kokoro_load_ms,
                self._kokoro_model_path.name,
                warm_voice,
                warm_speed,
            )
        except Exception as ex:
            self._kokoro = None
            self._kokoro_error = str(ex)
            LOG.warning("tts: Kokoro warm-load failed (falling back to SAPI): %s", ex)
        finally:
            self._kokoro_loading = False
            self._kokoro_ready_ev.set()

    def wait_ready(self, timeout: float = 6.0) -> bool:
        return self._kokoro_ready_ev.wait(timeout=timeout)

    def info(self) -> Dict[str, Any]:
        cfg = read_voice_config()
        resolved_voice = self._resolve_voice(str(cfg["voice"]), self._kokoro_voices) if self._kokoro_voices else str(cfg["voice"])
        return {
            "kokoroReady": self._kokoro is not None,
            "kokoroLoading": self._kokoro_loading,
            "kokoroModel": self._kokoro_model_path.name if self._kokoro_model_path else "",
            "kokoroVoice": resolved_voice,
            "kokoroSpeed": float(cfg["speed"]),
            "kokoroLoadMs": self._kokoro_load_ms,
            "kokoroError": self._kokoro_error,
            "dspVectorized": _DSP_VECTORIZED,
        }

    def active_backend(self) -> str:
        if get_cartesia_key():
            return "cartesia-sonic-3"
        if self._kokoro is not None:
            return "kokoro-82m-onnx"
        if self._kokoro_loading:
            return "kokoro-82m-onnx-loading"
        if os.name == "nt":
            return "windows-sapi"
        return "pyttsx3" if pyttsx3 is not None else "none"

    def synthesize(
        self,
        text: str,
        in_car: bool = True,
        voice: Optional[str] = None,
        speed: Optional[float] = None,
    ) -> Tuple[Optional[bytes], int, str]:
        """Returns (pcm16_bytes, sample_rate, backend_used)."""
        clean = " ".join((text or "").strip().split())
        if not clean:
            return None, SAMPLE_RATE, "empty"

        # Tier 1: Cartesia Sonic-3
        ck = get_cartesia_key()
        if ck:
            voice_id = os.environ.get("CARTESIA_VOICE_ID", "a0e99841-438c-4a64-b679-ae501e7d6091")
            payload = {
                "model_id": "sonic-3",
                "transcript": clean,
                "voice": {"mode": "id", "id": voice_id},
                "output_format": {"container": "raw", "encoding": "pcm_s16le", "sample_rate": SAMPLE_RATE},
                "language": "en",
            }
            code, raw = HTTP.post_bytes(
                CARTESIA_TTS_URL,
                json.dumps(payload).encode("utf-8"),
                "application/json",
                timeout=6.0,
                headers={"X-API-Key": ck, "Cartesia-Version": "2024-06-10"},
            )
            if code == 200 and len(raw) > 200:
                return raw, SAMPLE_RATE, "cartesia-sonic-3"

        # Tier 2: Local Kokoro-82M ONNX (briefly wait if still finishing startup warm-load)
        if self._kokoro is None and self._kokoro_loading:
            self._kokoro_ready_ev.wait(timeout=3.0)
        if self._kokoro is not None and np is not None:
            try:
                cfg = read_voice_config()
                req_voice = (voice or "").strip() or str(cfg["voice"])
                use_voice = self._resolve_voice(req_voice, self._kokoro_voices)
                use_speed = float(speed) if speed is not None else float(cfg["speed"])
                use_speed = max(0.7, min(1.5, use_speed))
                use_lang = _infer_kokoro_lang(use_voice) if voice else (
                    str(cfg["lang"]) if use_voice == cfg["voice"] else _infer_kokoro_lang(use_voice)
                )
                with self._kokoro_infer_lock:
                    samples, sr = self._kokoro.create(clean, voice=use_voice, speed=use_speed, lang=use_lang)
                pcm = np.clip(samples * 32767.0, -32767.0, 32767.0).astype(np.int16).tobytes()
                return pcm, int(sr), "kokoro-82m-onnx"
            except Exception as ex:
                LOG.warning("tts: Kokoro synthesis failed (falling back to SAPI): %s", ex)

        # Tier 3: Windows SAPI (System.Speech to WAV -> PCM so in-car Pit Radio DSP works out of the box!)
        if os.name == "nt":
            wav_path = Path(tempfile.gettempdir()) / f"paddock-tts-{int(time.time() * 1000)}.wav"
            try:
                # Pass text via env var to prevent any PowerShell escaping issues
                env = dict(os.environ)
                env["PADDOCK_TTS_TEXT"] = clean
                env["PADDOCK_TTS_OUT"] = str(wav_path)
                ps_script = (
                    "Add-Type -AssemblyName System.Speech; "
                    "$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
                    "$s.Rate = 2; "
                    "$s.SetOutputToWaveFile($env:PADDOCK_TTS_OUT); "
                    "$s.Speak($env:PADDOCK_TTS_TEXT); "
                    "$s.Dispose()"
                )
                subprocess.run(
                    ["powershell", "-NoProfile", "-NonInteractive", "-Command", ps_script],
                    env=env,
                    capture_output=True,
                    timeout=6.0,
                    creationflags=0x08000000,
                )
                if wav_path.is_file():
                    pcm, sr = wav_to_pcm16(wav_path.read_bytes())
                    wav_path.unlink(missing_ok=True)
                    if pcm:
                        return pcm, sr, "windows-sapi"
            except Exception:
                wav_path.unlink(missing_ok=True)

        # Tier 3b: pyttsx3 fallback
        if pyttsx3 is not None:
            try:
                eng = pyttsx3.init()
                eng.setProperty("rate", 195)
                eng.say(clean)
                eng.runAndWait()
                return None, SAMPLE_RATE, "pyttsx3"
            except Exception:
                pass

        return None, SAMPLE_RATE, "none"

    def synthesize_benchmark(
        self,
        text: str = DEFAULT_TEST_TTS_TEXT,
        in_car: bool = True,
        play: bool = False,
        voice: Optional[str] = None,
        speed: Optional[float] = None,
    ) -> Dict[str, Any]:
        """Dry-run (play=False default) or live end-to-end TTS + Pit Radio DSP benchmark."""
        if self._kokoro is None and self._kokoro_loading:
            self.wait_ready(timeout=8.0)

        cfg = read_voice_config()
        req_voice = (voice or "").strip() or str(cfg["voice"])
        resolved_voice = self._resolve_voice(req_voice, self._kokoro_voices) if self._kokoro_voices else req_voice
        use_speed = max(0.7, min(1.5, float(speed) if speed is not None else float(cfg["speed"])))

        t0 = time.perf_counter()
        pcm, sr, backend = self.synthesize(text, in_car=in_car, voice=voice, speed=speed)
        t_synth = time.perf_counter()

        dsp_ms = 0.0
        wav_bytes = b""
        duration_sec = 0.0
        if pcm:
            if in_car:
                t_dsp0 = time.perf_counter()
                pcm = apply_pit_radio_dsp(pcm, sr)
                dsp_ms = round((time.perf_counter() - t_dsp0) * 1000.0, 2)
            wav_bytes = pcm16_to_wav(pcm, sr)
            duration_sec = round((len(pcm) / float(SAMPLE_WIDTH)) / float(max(1, sr)), 3)
            if play:
                self._play_wav(wav_bytes)

        synth_ms = round((t_synth - t0) * 1000.0, 2)
        total_ms = round((time.perf_counter() - t0) * 1000.0, 2)
        return {
            "ok": bool(pcm),
            "text": text,
            "backend": backend,
            "voice": resolved_voice if backend == "kokoro-82m-onnx" else backend,
            "speed": use_speed,
            "sampleRate": sr,
            "synthMs": synth_ms,
            "dspMs": dsp_ms,
            "totalMs": total_ms,
            "wavBytes": len(wav_bytes),
            "durationSec": duration_sec,
            "dspApplied": bool(in_car and pcm),
            "dspVectorized": _DSP_VECTORIZED,
            "played": bool(play and pcm),
        }

    def speak(self, text: str, in_car: bool = True, play: bool = True) -> Tuple[str, float]:
        t0 = time.perf_counter()
        pcm, sr, backend = self.synthesize(text, in_car=in_car)
        if pcm:
            if in_car:
                pcm = apply_pit_radio_dsp(pcm, sr)
            wav_bytes = pcm16_to_wav(pcm, sr)
            if play:
                self._play_wav(wav_bytes)
        ms = round((time.perf_counter() - t0) * 1000.0, 1)
        return backend, ms

    def _play_wav(self, wav_bytes: bytes) -> None:
        with self._play_lock:
            if winsound is not None:
                try:
                    winsound.PlaySound(wav_bytes, winsound.SND_MEMORY)
                    return
                except Exception:
                    pass
            if sd is not None and np is not None:
                try:
                    pcm, sr = wav_to_pcm16(wav_bytes)
                    arr = np.frombuffer(pcm, dtype=np.int16)
                    sd.play(arr, sr)
                    sd.wait()
                except Exception:
                    pass


# ---------------- OpenRouter Multi-Tier LLM Router & Tools ----------------
IN_CAR_TOOLS: List[Dict[str, Any]] = [
    {
        "type": "function",
        "function": {
            "name": "set_pit_stop",
            "description": "Configure the driver's next iRacing pit stop in-process and verify PitSvFlags/PitSvFuel.",
            "parameters": {
                "type": "object",
                "properties": {
                    "clear": {"type": "boolean", "description": "Clear all pit services first."},
                    "tires": {
                        "type": "string",
                        "enum": ["all", "none", "left", "right", "fronts", "rears"],
                        "description": "Tire change group.",
                    },
                    "fuel_l": {"type": "number", "description": "Fuel to add in liters (0 clears fuel)."},
                    "fuel_gal": {"type": "number", "description": "Fuel to add in US gallons (0 clears fuel)."},
                    "fuel_mode": {
                        "type": "string",
                        "enum": ["to_end", "full", "none"],
                        "description": "Auto-calc fuel to finish, full tank, or clear fuel.",
                    },
                    "ws": {"type": "boolean", "description": "Windshield tear-off."},
                    "fr": {"type": "boolean", "description": "Fast repair."},
                },
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "cockpit_control",
            "description": "Trigger safe in-car cockpit controls (key, haptics class, haflags, ovpreset, ovalloff, ovtoggle, deltaon, deltaref, tvdir).",
            "parameters": {
                "type": "object",
                "properties": {
                    "command": {
                        "type": "string",
                        "enum": ["key", "haptics", "haflags", "ovpreset", "ovalloff", "ovtoggle", "deltaon", "deltaref", "tvdir"],
                    },
                    "arg": {"type": "string"},
                },
                "required": ["command", "arg"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "session_control",
            "description": "Execute session/replay controls (key=get-out/pause, or replay rpback10/rpplay/rppause/rpfwd10/rplive).",
            "parameters": {
                "type": "object",
                "properties": {
                    "command": {"type": "string", "enum": ["key", "rpback10", "rpplay", "rppause", "rpfwd10", "rplive"]},
                    "arg": {"type": "string"},
                },
                "required": ["command"],
            },
        },
    },
]

COMMANDER_TOOLS: List[Dict[str, Any]] = [
    {
        "type": "function",
        "function": {
            "name": "launch_drive",
            "description": "Launch a practice, AI race, or My Drive session when out of the car (mddrive, mdpick, mdstart, ailevel, airace a=again, rwlaunch).",
            "parameters": {
                "type": "object",
                "properties": {
                    "command": {"type": "string", "enum": ["mddrive", "mdpick", "mdstart", "ailevel", "airace", "rwlaunch"]},
                    "arg": {"type": "string"},
                },
                "required": ["command", "arg"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "official_calendar",
            "description": "Fetch upcoming iRacing official race series schedule and session times.",
            "parameters": {"type": "object", "properties": {}},
        },
    },
    {
        "type": "function",
        "function": {
            "name": "post_race_debrief",
            "description": "Fetch latest race debrief and 60 Hz physics coaching data for deep Tier-2 Claude Sonnet analysis.",
            "parameters": {
                "type": "object",
                "properties": {"question": {"type": "string"}},
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "media_control",
            "description": "Control Shorts renderer, race library, YouTube, or Office HomePod music playback.",
            "parameters": {
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": ["music_play", "music_pause", "music_toggle", "music_next", "music_vol_up", "music_vol_down", "library_status", "shorts_status"],
                    }
                },
                "required": ["action"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "room_control",
            "description": "Control office lights scenes (race, ignition, showroom, bright, dim, off, toggle) or AC climate.",
            "parameters": {
                "type": "object",
                "properties": {
                    "target": {"type": "string", "enum": ["room", "ac"]},
                    "action": {"type": "string"},
                },
                "required": ["target", "action"],
            },
        },
    },
]

IN_CAR_SYSTEM_PROMPT = (
    "You are Peter's F1/GT3 live race engineer on pit radio. "
    "RULES: "
    "1. STRICT TELEMETRY GROUNDING: state ONLY numbers present in the TELEMETRY JSON. Never invent gaps, lap times, fuel, or tire wear. If a value is null, say 'No reading.' "
    "2. STRICT BREVITY: 5 to 15 words maximum. Crisp pit-radio cadence, plain spoken English, zero markdown, zero emojis. "
    "3. BANNED FILLER OPENERS: NEVER begin with 'Sure', 'Copy that', 'Got it', 'Okay', 'Of course', 'Certainly', 'I've', 'I have', 'We're', or 'We are'. Start directly with the fact or action. "
    "4. Respect display units in TELEMETRY.units (imperial=gallons/F, metric=liters/C). "
    "5. When Peter asks to change pit stop fuel, tires, tear-off, or fast repair, call set_pit_stop immediately and report the verified result."
)

_BANNED_OPENERS_RE = re.compile(
    r"^(?:(?:sure|copy that|got it|okay|ok|of course|certainly|roger that|understood|alright)[,!.\s:-]+|"
    r"(?:i['\u2019]ve|i have|we['\u2019]re|we are)\s+)+",
    re.IGNORECASE,
)


def clean_in_car_reply(text: str) -> str:
    s = (text or "").replace("*", "").replace("`", "").replace("#", "")
    s = " ".join(s.strip().split())
    if not s:
        return "Copy."
    stripped = _BANNED_OPENERS_RE.sub("", s).strip()
    if len(stripped.split()) >= 2:
        s = stripped[0].upper() + stripped[1:] if len(stripped) > 1 else stripped.upper()
    words = s.split()
    if len(words) > 15:
        s = " ".join(words[:15]).rstrip(",;:") + "."
    return s

COMMANDER_SYSTEM_PROMPT = (
    "You are Paddock, Peter's sim-rig Cockpit Commander (out of the car). "
    "Be concise, plain English, max 2 short sentences unless giving a post-race debrief. "
    "Use the provided tools for drives, official calendar, post-race debriefs, Shorts/YouTube/HomePod media, and room lights/AC."
)


class PitRadioRouter:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._memory: Deque[Dict[str, str]] = collections.deque(maxlen=8)  # 4 user/assistant turns
        self._session_sig = ""

    def reset_memory(self) -> None:
        with self._lock:
            self._memory.clear()

    def fetch_context(self) -> Dict[str, Any]:
        ctx = HTTP.get_json(f"{IRDASH_BASE}/api/engineer/context", timeout=1.2)
        if not ctx or "connected" not in ctx:
            # Graceful fallback to legacy /api/engineer if /api/engineer/context isn't wired yet
            legacy = HTTP.get_json(f"{IRDASH_BASE}/api/engineer", timeout=1.2)
            if legacy and "connected" in legacy:
                legacy.setdefault("straightSafe", True)
                return legacy
            return {"connected": False, "onTrack": False, "straightSafe": True}
        return ctx

    def _call_openrouter(
        self,
        model: str,
        messages: List[Dict[str, Any]],
        tools: Optional[List[Dict[str, Any]]] = None,
        max_tokens: int = 110,
        latency_sort: bool = True,
        disable_reasoning: bool = True,
    ) -> Tuple[Optional[Dict[str, Any]], str]:
        api_key = get_openrouter_key()
        if not api_key:
            return None, "missing_openrouter_key"

        payload: Dict[str, Any] = {
            "model": model,
            "messages": messages,
            "temperature": 0.2,
            "max_tokens": max_tokens,
        }
        if latency_sort:
            payload["provider"] = {"sort": "latency"}
        if disable_reasoning:
            payload["reasoning"] = {"effort": "none"}
        if tools:
            payload["tools"] = tools
            payload["tool_choice"] = "auto"

        hdrs = {
            "Authorization": f"Bearer {api_key}",
            "HTTP-Referer": "http://localhost:8199",
            "X-Title": "Paddock Pit Radio",
        }
        code, js = HTTP.post_json(OPENROUTER_URL, payload, timeout=9.0, headers=hdrs)
        if code == 200 and isinstance(js, dict) and js.get("choices"):
            return js["choices"][0]["message"], model
        return None, f"http_{code}"

    def _call_in_car_llm(self, messages: List[Dict[str, Any]], tools: Optional[List[Dict[str, Any]]]) -> Tuple[Optional[Dict[str, Any]], str]:
        msg, used = self._call_openrouter(
            "google/gemini-2.5-flash",
            messages,
            tools=tools,
            max_tokens=90,
            latency_sort=True,
            disable_reasoning=True,
        )
        if msg is not None:
            return msg, used
        # Automatic low-latency fallback
        return self._call_openrouter(
            "openai/gpt-4o-mini",
            messages,
            tools=tools,
            max_tokens=90,
            latency_sort=True,
            disable_reasoning=False,
        )

    def _exec_tool(self, name: str, args: Dict[str, Any], user_text: str) -> Dict[str, Any]:
        paddock_hdr = {"X-Paddock": "1"}
        if name == "set_pit_stop":
            code, res = HTTP.post_json(f"{IRDASH_BASE}/api/pit/macro", args, timeout=3.0, headers=paddock_hdr)
            res["httpStatus"] = code
            return res

        if name in ("cockpit_control", "session_control"):
            cmd = str(args.get("command", "")).strip().lower()
            arg = str(args.get("arg", "")).strip()
            # Map legacy / model-invented command aliases onto real irdash /api/do commands
            if cmd == "tvdirector":
                cmd = "tvdir"
            elif cmd == "overlays":
                alow = arg.lower()
                if alow in ("off", "none", "alloff"):
                    cmd, arg = "ovalloff", ""
                elif alow in ("race", "practice", "quali", "minimal", "friends"):
                    cmd = "ovpreset"
                elif alow == "on":
                    cmd, arg = "ovpreset", "race"
                else:
                    cmd = "ovtoggle"
            elif cmd == "replay":
                alow = arg.lower()
                if alow in ("play", "pause", "live", "back10", "fwd10"):
                    cmd, arg = "rp" + alow, ""
                else:
                    cmd, arg = "rpback10", ""
            elif cmd.startswith("rp") and not arg:
                arg = ""
            q = urllib.parse.urlencode({"c": cmd, "a": arg})
            return HTTP.get_json(f"{IRDASH_BASE}/api/do?{q}", timeout=2.5, headers=paddock_hdr)

        if name == "launch_drive":
            cmd = str(args.get("command", "mddrive")).strip().lower()
            arg = str(args.get("arg", "")).strip()
            if cmd == "aiagain":
                cmd, arg = "airace", "again"
            elif cmd in ("drive", "mydrive"):
                if arg.lower() == "start":
                    cmd, arg = "mdstart", ""
                else:
                    cmd = "mddrive"
            q = urllib.parse.urlencode({"c": cmd, "a": arg})
            return HTTP.get_json(f"{IRDASH_BASE}/api/do?{q}", timeout=3.0, headers=paddock_hdr)

        if name == "official_calendar":
            return HTTP.get_json(f"{IRDASH_BASE}/official", timeout=3.0)

        if name == "post_race_debrief":
            debrief = HTTP.get_json(f"{IRDASH_BASE}/debrief", timeout=4.0)
            coaching = HTTP.get_json(f"{IRDASH_BASE}/api/coaching", timeout=4.0)
            # Tier-2 deep analysis via Claude Sonnet 4
            summary_prompt = [
                {
                    "role": "system",
                    "content": "You are a pro motorsport race engineer giving Peter a spoken post-race debrief. Keep it crisp (3-4 sentences), concrete, and grounded strictly in the provided debrief and 60Hz coaching JSON.",
                },
                {
                    "role": "user",
                    "content": f"Question: {args.get('question') or user_text}\nDEBRIEF: {json.dumps(debrief)[:4500]}\nCOACHING: {json.dumps(coaching)[:4500]}",
                },
            ]
            msg, model_used = self._call_openrouter(
                "anthropic/claude-sonnet-4",
                summary_prompt,
                tools=None,
                max_tokens=220,
                latency_sort=False,
                disable_reasoning=False,
            )
            if msg and msg.get("content"):
                return {"ok": True, "model": model_used, "debrief": msg["content"].strip()}
            return {"ok": True, "debrief": debrief, "coaching": coaching}

        if name == "media_control":
            act = str(args.get("action", "")).strip()
            if act == "library_status":
                return HTTP.get_json(f"{IRDASH_BASE}/api/library", timeout=3.0)
            if act == "shorts_status":
                return HTTP.get_json(f"{IRDASH_BASE}/api/shorts", timeout=3.0)
            q = urllib.parse.urlencode({"c": "room", "a": act})
            return HTTP.get_json(f"{IRDASH_BASE}/api/do?{q}", timeout=3.0, headers=paddock_hdr)

        if name == "room_control":
            target = str(args.get("target", "room")).strip()
            act = str(args.get("action", "")).strip()
            if target == "ac" and act in ("status", "temp"):
                return HTTP.get_json(f"{IRDASH_BASE}/ac", timeout=3.0)
            q = urllib.parse.urlencode({"c": target, "a": act})
            return HTTP.get_json(f"{IRDASH_BASE}/api/do?{q}", timeout=3.0, headers=paddock_hdr)

        return {"ok": False, "error": f"Unknown tool: {name}"}

    def ask(self, text: str, mode: str = "auto") -> Dict[str, Any]:
        t0 = time.perf_counter()
        ctx = self.fetch_context()
        in_car = (mode == "in_car") or (mode == "auto" and bool(ctx.get("connected")) and bool(ctx.get("onTrack")))
        resolved_mode = "in_car" if in_car else "commander"

        # Reset 4-turn memory automatically when track/session changes
        sig = f"{ctx.get('track', '')}|{ctx.get('car', '')}|{ctx.get('sessionType', '')}"
        with self._lock:
            if sig != self._session_sig:
                self._memory.clear()
                self._session_sig = sig
            history = list(self._memory)

        # Offline zero-key fallback: use irdash's local /api/engineer/ask directly
        if not get_openrouter_key():
            q = urllib.parse.urlencode({"q": text})
            local = HTTP.get_json(f"{IRDASH_BASE}/api/engineer/ask?{q}", timeout=1.5)
            say = local.get("say") or "OpenRouter key not configured."
            return {
                "ok": True,
                "mode": resolved_mode,
                "model": "local-engineer-fallback",
                "reply": say,
                "toolsCalled": [],
                "llmMs": round((time.perf_counter() - t0) * 1000.0, 1),
            }

        sys_prompt = IN_CAR_SYSTEM_PROMPT if in_car else COMMANDER_SYSTEM_PROMPT
        tools = IN_CAR_TOOLS if in_car else COMMANDER_TOOLS
        merged_system = sys_prompt + "\nTELEMETRY: " + json.dumps(ctx, separators=(",", ":"))
        messages: List[Dict[str, Any]] = [
            {"role": "system", "content": merged_system},
        ]
        messages.extend(history)
        messages.append({"role": "user", "content": text})

        tools_called: List[Dict[str, Any]] = []
        msg, model_used = self._call_in_car_llm(messages, tools)
        if msg is None:
            return {
                "ok": False,
                "mode": resolved_mode,
                "model": model_used,
                "reply": "Radio link unavailable.",
                "toolsCalled": [],
                "llmMs": round((time.perf_counter() - t0) * 1000.0, 1),
            }

        # Execute tool calls if requested (single fast tool roundtrip)
        tcalls = msg.get("tool_calls") or []
        final_reply = (msg.get("content") or "").strip()
        if tcalls:
            messages.append(msg)
            for tc in tcalls:
                fn = tc.get("function", {})
                fname = fn.get("name", "")
                raw_args = fn.get("arguments", "{}")
                try:
                    parsed_args = json.loads(raw_args) if isinstance(raw_args, str) else dict(raw_args)
                except Exception:
                    parsed_args = {}
                result = self._exec_tool(fname, parsed_args, text)
                tools_called.append({"name": fname, "args": parsed_args, "result": result})
                messages.append(
                    {
                        "role": "tool",
                        "tool_call_id": tc.get("id", fname),
                        "content": json.dumps(result, separators=(",", ":"))[:1600],
                    }
                )
            # If Tier-2 Claude debrief already returned a polished speech reply, use it directly
            if len(tools_called) == 1 and tools_called[0]["name"] == "post_race_debrief" and isinstance(tools_called[0]["result"].get("debrief"), str):
                final_reply = tools_called[0]["result"]["debrief"]
                model_used = tools_called[0]["result"].get("model", "anthropic/claude-sonnet-4")
            else:
                follow, model2 = self._call_in_car_llm(messages, tools=None)
                if follow and follow.get("content"):
                    final_reply = follow["content"].strip()
                    model_used = model2

        if in_car:
            final_reply = clean_in_car_reply(final_reply)

        if not final_reply:
            final_reply = "Copy."

        with self._lock:
            self._memory.append({"role": "user", "content": text})
            self._memory.append({"role": "assistant", "content": final_reply})

        return {
            "ok": True,
            "mode": resolved_mode,
            "model": model_used,
            "reply": final_reply,
            "toolsCalled": tools_called,
            "llmMs": round((time.perf_counter() - t0) * 1000.0, 1),
        }


# ---------------- Sidecar Coordinator & HTTP Server ----------------
class VoiceSidecar:
    def __init__(self) -> None:
        self.mic = WarmMicCapture()
        self.stt = SttEngine()
        self.tts = TtsEngine()
        self.router = PitRadioRouter()
        self._lock = threading.Lock()
        self._dg_stream: Optional[Dict[str, Any]] = None
        self.state = "ready"
        self.last_heard = ""
        self.last_reply = ""
        self.last_mode = "in_car"
        self.last_latency: Dict[str, float] = {}
        self.last_error = ""

    def ptt_down(self) -> Dict[str, Any]:
        with self._lock:
            if self.mic.is_capturing:
                return {"ok": True, "state": "listening", "alreadyListening": True}
            stream_q: Optional[queue.Queue] = None
            self._dg_stream = None
            if get_deepgram_key() and websockets is not None and self.mic.backend == "sounddevice":
                stream_q = queue.Queue(maxsize=256)
                self._dg_stream = self.stt.start_deepgram_stream(stream_q)
            started = self.mic.start_ptt(stream_queue=stream_q)
            self.state = "listening" if started else "error"
            if not started:
                self.last_error = self.mic.last_error or "No microphone available"
            LOG.info("ptt_down: ok=%s state=%s backend=%s", started, self.state, self.mic.backend)
            return {"ok": started, "state": self.state, "micBackend": self.mic.backend, "error": self.last_error if not started else ""}

    def ptt_up(self, mode: str = "auto", speak: bool = True) -> Dict[str, Any]:
        with self._lock:
            dg = self._dg_stream
            self._dg_stream = None
            self.state = "thinking"

        def _worker() -> None:
            t_start = time.perf_counter()
            try:
                pcm = self.mic.stop_ptt()
                t_stt0 = time.perf_counter()
                transcript, stt_backend = self.stt.transcribe(pcm, dg_stream=dg)
                stt_ms = round((time.perf_counter() - t_stt0) * 1000.0, 1)
                if not transcript:
                    with self._lock:
                        self.state = "ready"
                        self.last_error = "No speech detected"
                    LOG.info("ptt_up: empty speech (stt=%s %.1fms)", stt_backend, stt_ms)
                    return
                res = self.ask_text(transcript, mode=mode, speak=speak)
                total_ms = round((time.perf_counter() - t_start) * 1000.0, 1)
                with self._lock:
                    lat = dict(self.last_latency)
                    lat["stt"] = stt_ms
                    lat["total"] = total_ms
                    self.last_latency = lat
                LOG.info(
                    "ptt_up: stt=%s(%.0fms) model=%s llm=%.0fms tts=%s(%.0fms) total=%.0fms",
                    stt_backend,
                    stt_ms,
                    res.get("model", ""),
                    float(res.get("latencyMs", {}).get("llm", 0.0)),
                    res.get("ttsBackend", ""),
                    float(res.get("latencyMs", {}).get("tts", 0.0)),
                    total_ms,
                )
            except Exception as ex:
                LOG.exception("ptt_up worker error: %s", ex)
                with self._lock:
                    self.state = "ready"
                    self.last_error = str(ex)

        th = threading.Thread(target=_worker, name="PttUpWorker", daemon=True)
        th.start()
        return {"ok": True, "state": "thinking"}

    def ptt_toggle(self, mode: str = "auto") -> Dict[str, Any]:
        if self.mic.is_capturing and self.state == "listening":
            return self.ptt_up(mode=mode)
        return self.ptt_down()

    def ask_text(self, text: str, mode: str = "auto", speak: bool = True) -> Dict[str, Any]:
        t0 = time.perf_counter()
        with self._lock:
            self.state = "thinking"
            self.last_heard = text
            self.last_error = ""

        ans = self.router.ask(text, mode=mode)
        reply = ans.get("reply", "")
        in_car = ans.get("mode") == "in_car"
        tts_backend = "skipped"
        tts_ms = 0.0

        if speak and reply:
            with self._lock:
                self.state = "speaking"
            tts_backend, tts_ms = self.tts.speak(reply, in_car=in_car)

        total_ms = round((time.perf_counter() - t0) * 1000.0, 1)
        lat = {"llm": ans.get("llmMs", 0.0), "tts": tts_ms, "total": total_ms}
        with self._lock:
            self.state = "ready"
            self.last_reply = reply
            self.last_mode = ans.get("mode", "in_car")
            self.last_latency = lat

        return {
            "ok": bool(ans.get("ok")),
            "mode": ans.get("mode"),
            "model": ans.get("model"),
            "transcript": text,
            "reply": reply,
            "toolsCalled": ans.get("toolsCalled", []),
            "ttsBackend": tts_backend,
            "latencyMs": lat,
        }

    def proactive(self, text: str, priority: str = "normal", mode: str = "in_car", play: bool = True) -> Dict[str, Any]:
        urgent = priority.lower() == "urgent"
        ctx = self.router.fetch_context()
        straight_safe = bool(ctx.get("straightSafe", True))
        if not urgent and not straight_safe:
            return {"ok": True, "spoken": False, "deferredReason": "cornering_load"}
        if not urgent and is_crewchief_speaking():
            return {"ok": True, "spoken": False, "deferredReason": "crewchief_speaking"}
        if self.mic.is_capturing:
            return {"ok": True, "spoken": False, "deferredReason": "driver_talking"}

        tts_backend, tts_ms = self.tts.speak(text, in_car=(mode == "in_car"), play=play)
        with self._lock:
            self.last_reply = text
        return {"ok": True, "spoken": bool(play), "played": bool(play), "ttsBackend": tts_backend, "ttsMs": tts_ms}

    def status(self) -> Dict[str, Any]:
        # Query WASAPI CrewChief meter & TTS metadata outside self._lock so COM never blocks state transitions
        cc_speaking = is_crewchief_speaking()
        tts_backend = self.tts.active_backend()
        tts_info = self.tts.info()
        stt_backend = self.stt.active_backend()
        with self._lock:
            turns = len(self.router._memory) // 2
            state = self.state
            last_mode = self.last_mode
            last_heard = self.last_heard
            last_reply = self.last_reply
            last_latency = dict(self.last_latency)
            last_error = self.last_error
        return {
            "ok": True,
            "service": "paddock-voice",
            "port": 8198,
            "state": state,
            "mode": last_mode,
            "micBackend": self.mic.backend,
            "sttBackend": stt_backend,
            "ttsBackend": tts_backend,
            **tts_info,
            "llmConfigured": bool(get_openrouter_key()),
            "deepgramConfigured": bool(get_deepgram_key()),
            "cartesiaConfigured": bool(get_cartesia_key()),
            "crewChiefMeterAvailable": HAS_PYCAW,
            "crewChiefSpeaking": cc_speaking,
            "turns": turns,
            "lastHeard": last_heard,
            "lastReply": last_reply,
            "latencyMs": last_latency,
            "error": last_error,
        }


SIDECAR: Optional[VoiceSidecar] = None


class SidecarHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt: str, *args: Any) -> None:
        return  # quiet localhost sidecar

    def _send_json(self, code: int, obj: Dict[str, Any]) -> None:
        raw = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(raw)

    def _read_json(self) -> Dict[str, Any]:
        cl = int(self.headers.get("Content-Length", "0") or "0")
        if cl <= 0 or cl > 65536:
            return {}
        raw = self.rfile.read(cl)
        try:
            obj = json.loads(raw.decode("utf-8", errors="replace"))
            return obj if isinstance(obj, dict) else {}
        except Exception:
            return {}

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Paddock")
        self.end_headers()

    def do_GET(self) -> None:
        assert SIDECAR is not None
        parsed = urllib.parse.urlsplit(self.path)
        path = parsed.path
        if path in ("/", "/health", "/status"):
            self._send_json(200, SIDECAR.status())
            return
        if path == "/test_tts":
            qs = urllib.parse.parse_qs(parsed.query)
            text = (qs.get("text", [DEFAULT_TEST_TTS_TEXT])[0] or DEFAULT_TEST_TTS_TEXT).strip()
            play = str(qs.get("play", ["false"])[0]).strip().lower() in ("1", "true", "yes")
            dsp_raw = qs.get("dsp", qs.get("in_car", ["true"]))[0]
            in_car = str(dsp_raw).strip().lower() not in ("0", "false", "no")
            voice = (qs.get("voice", [""])[0] or "").strip() or None
            speed_raw = (qs.get("speed", [""])[0] or "").strip()
            speed: Optional[float] = None
            if speed_raw:
                try:
                    speed = float(speed_raw)
                except Exception:
                    speed = None
            res = SIDECAR.tts.synthesize_benchmark(text=text, in_car=in_car, play=play, voice=voice, speed=speed)
            self._send_json(200, res)
            return
        self._send_json(404, {"ok": False, "error": "not_found"})

    def do_POST(self) -> None:
        assert SIDECAR is not None
        path = urllib.parse.urlsplit(self.path).path
        body = self._read_json()

        if path == "/test_tts":
            text = str(body.get("text", DEFAULT_TEST_TTS_TEXT)).strip() or DEFAULT_TEST_TTS_TEXT
            play = bool(body.get("play", False))
            in_car = bool(body.get("dsp", body.get("in_car", True)))
            voice = str(body.get("voice", "")).strip() or None
            speed_val = body.get("speed")
            speed: Optional[float] = None
            if speed_val is not None:
                try:
                    speed = float(speed_val)
                except Exception:
                    speed = None
            res = SIDECAR.tts.synthesize_benchmark(text=text, in_car=in_car, play=play, voice=voice, speed=speed)
            self._send_json(200, res)
            return
        if path == "/ptt/down":
            self._send_json(200, SIDECAR.ptt_down())
            return
        if path == "/ptt/up":
            self._send_json(200, SIDECAR.ptt_up(mode=str(body.get("mode", "auto")), speak=bool(body.get("speak", True))))
            return
        if path == "/ptt/toggle":
            self._send_json(200, SIDECAR.ptt_toggle(mode=str(body.get("mode", "auto"))))
            return
        if path == "/ask":
            txt = str(body.get("text", "")).strip()
            if not txt:
                self._send_json(400, {"ok": False, "error": "missing_text"})
                return
            self._send_json(200, SIDECAR.ask_text(txt, mode=str(body.get("mode", "auto")), speak=bool(body.get("speak", True))))
            return
        if path == "/proactive":
            txt = str(body.get("text", "")).strip()
            if not txt:
                self._send_json(400, {"ok": False, "error": "missing_text"})
                return
            self._send_json(
                200,
                SIDECAR.proactive(
                    txt,
                    priority=str(body.get("priority", "normal")),
                    mode=str(body.get("mode", "in_car")),
                    play=bool(body.get("play", True)),
                ),
            )
            return
        if path == "/reset":
            SIDECAR.router.reset_memory()
            self._send_json(200, {"ok": True, "turns": 0})
            return
        self._send_json(404, {"ok": False, "error": "not_found"})


def main() -> int:
    global SIDECAR
    host = "127.0.0.1"
    port = int(os.environ.get("PADDOCK_VOICE_PORT", "8198"))
    if "--port" in sys.argv:
        idx = sys.argv.index("--port")
        if idx + 1 < len(sys.argv):
            port = int(sys.argv[idx + 1])

    if "--check" in sys.argv:
        sidecar = VoiceSidecar()
        sidecar.tts.wait_ready(timeout=8.0)
        print(json.dumps(sidecar.status(), indent=2))
        return 0

    SIDECAR = VoiceSidecar()
    server = ThreadingHTTPServer((host, port), SidecarHandler)
    msg = f"paddock-voice listening on http://{host}:{port} (mic={SIDECAR.mic.backend}, stt={SIDECAR.stt.active_backend()}, tts={SIDECAR.tts.active_backend()})"
    LOG.info(msg)
    print(msg, flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
