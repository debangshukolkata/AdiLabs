"""AdiLabs probe 3: which Gemini models answer on Vertex AI, and do the features an agent needs work.

Run by gemini.ps1 with the probe venv:  python gemini_probe.py <project> [location]
Prints one table of models, then feature checks on the best model that answered. Sends only tiny test prompts.
"""

from __future__ import annotations

import os
import struct
import sys
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

try:
    import truststore

    truststore.inject_into_ssl()  # company TLS inspection: trust the Windows certificate store
    TLS = "truststore on"
except Exception as error:  # noqa: BLE001 - a probe reports, it does not stop
    TLS = f"truststore OFF ({type(error).__name__})"

from google import genai
from google.genai import types

# Best first: the first one that answers is used for the feature checks.
CANDIDATES = [
    "gemini-4-argon",
    "gemini-4-hydrogen",
    "gemini-4-carbon",
    "gemini-4-neon",
    "gemini-3.1-pro-preview",
    "gemini-3-pro-preview",
    "gemini-2.5-pro",
    "gemini-3.8-flash",
    "gemini-3-flash-preview",
    "gemini-2.5-flash",
    "gemini-2.5-flash-lite",
]
LINES: list[str] = []


def say(text: str = "") -> None:
    print(text, flush=True)
    LINES.append(text)


def short_error(error: Exception) -> str:
    code = getattr(error, "code", None)
    status = getattr(error, "status", None)
    message = str(getattr(error, "message", None) or error).replace("\n", " ")
    head = f"{code} {status}" if code else type(error).__name__
    return f"{head}: {message}"[:62]


def red_png() -> bytes:
    """A 32x32 red PNG built by hand (no Pillow needed)."""

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    rows = b"".join(b"\x00" + b"\xdc\x00\x00" * 32 for _ in range(32))
    header = struct.pack(">IIBBBBB", 32, 32, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def try_model(client: genai.Client, name: str) -> tuple[str, str, float]:
    started = time.time()
    try:
        reply = client.models.generate_content(
            model=name,
            contents="Reply with the single word: ready",
            config=types.GenerateContentConfig(max_output_tokens=2048),
        )
        text = (reply.text or "").strip().replace("\n", " ")[:20]
        return name, f"OK   '{text}'", time.time() - started
    except Exception as error:  # noqa: BLE001
        return name, "FAIL " + short_error(error), time.time() - started


def check(name: str, action) -> object | None:  # type: ignore[no-untyped-def]
    started = time.time()
    try:
        result, detail = action()
        say(f"  OK   {name:<28} {time.time() - started:5.1f}s  {detail}"[:100])
        return result
    except Exception as error:  # noqa: BLE001
        say(f"  FAIL {name:<28} {short_error(error)}"[:100])
        return None


def feature_checks(client: genai.Client, model: str) -> None:
    say(f"---------------- agent features on {model} ----------------")

    def streaming():  # type: ignore[no-untyped-def]
        chunks = list(client.models.generate_content_stream(model=model, contents="Count from 1 to 20, one per line."))
        return None, f"{len(chunks)} chunks"

    check("streaming", streaming)

    read_file = types.FunctionDeclaration(
        name="read_file",
        description="Read a text file from the project",
        parameters_json_schema={
            "type": "object",
            "properties": {"path": {"type": "string", "description": "Path relative to the project"}},
            "required": ["path"],
        },
    )
    tool_config = types.GenerateContentConfig(
        tools=[types.Tool(function_declarations=[read_file])],
        automatic_function_calling=types.AutomaticFunctionCallingConfig(disable=True),
    )
    question = types.Content(role="user", parts=[types.Part(text="What port is set in config.yaml? Read the file.")])

    def tool_call():  # type: ignore[no-untyped-def]
        reply = client.models.generate_content(model=model, contents=[question], config=tool_config)
        calls = reply.function_calls or []
        if not calls:
            raise RuntimeError("no function call returned: " + (reply.text or "")[:40])
        return reply, f"{calls[0].name}({dict(calls[0].args or {})})"

    first = check("tool call", tool_call)
    if first is not None:

        def round_trip():  # type: ignore[no-untyped-def]
            call = first.function_calls[0]
            answer = types.Content(
                role="user",
                parts=[types.Part.from_function_response(name=call.name, response={"content": "port: 8080\nmode: dev"})],
            )
            history = [question, first.candidates[0].content, answer]
            reply = client.models.generate_content(model=model, contents=history, config=tool_config)
            return None, (reply.text or "").strip().replace("\n", " ")[:40]

        check("tool result round trip", round_trip)

    def thinking():  # type: ignore[no-untyped-def]
        reply = client.models.generate_content(
            model=model,
            contents="What is 17 * 23? Answer with the number only.",
            config=types.GenerateContentConfig(thinking_config=types.ThinkingConfig(include_thoughts=True)),
        )
        usage = reply.usage_metadata
        return None, f"answer {(reply.text or '').strip()[:8]}  thought tokens {getattr(usage, 'thoughts_token_count', None)}"

    check("thinking", thinking)

    def image():  # type: ignore[no-untyped-def]
        reply = client.models.generate_content(
            model=model,
            contents=[types.Part.from_bytes(data=red_png(), mime_type="image/png"), "What colour is this image? One word."],
        )
        return None, (reply.text or "").strip()[:20]

    check("image input", image)

    # Implicit caching: the same long prefix twice; the second call should report cached tokens (cheaper).
    prefix = "You are a coding assistant. Rules follow.\n" + "".join(
        f"Rule {n}: keep functions small, name things fully, test what you change, never hide errors.\n" for n in range(400)
    )

    def caching():  # type: ignore[no-untyped-def]
        config = types.GenerateContentConfig(system_instruction=prefix, max_output_tokens=1024)
        client.models.generate_content(model=model, contents="Say ok.", config=config)
        time.sleep(3)
        reply = client.models.generate_content(model=model, contents="Say ok again.", config=config)
        usage = reply.usage_metadata
        return None, f"prompt {usage.prompt_token_count}  cached {usage.cached_content_token_count}"

    check("implicit prompt caching", caching)

    def token_count():  # type: ignore[no-untyped-def]
        counted = client.models.count_tokens(model=model, contents=prefix)
        return None, f"{counted.total_tokens} tokens"

    check("count tokens", token_count)


def main() -> None:
    project = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else os.environ.get("GOOGLE_CLOUD_PROJECT")
    location = sys.argv[2] if len(sys.argv) > 2 else "global"
    say("================ AdiLabs probe 3: Gemini on Vertex AI ================")
    try:
        import google.auth

        _, credentials_project = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
        project = project or credentials_project
    except Exception as error:  # noqa: BLE001
        say("Google sign-in for programs: FAIL " + short_error(error))
        say("Run in PowerShell:  gcloud auth application-default login   then run 3-Gemini.cmd again.")
        return
    shown = (project[:4] + "...") if project else "NONE (taken from the credentials)"
    say(f"project {shown}   location {location}   {TLS}   google-genai {genai.__version__}")
    client = genai.Client(
        vertexai=True, project=project or None, location=location, http_options=types.HttpOptions(timeout=90_000)
    )

    names = list(CANDIDATES)
    try:
        listed = sorted({m.name.split("/")[-1] for m in client.models.list(config={"query_base": True}) if "gemini" in (m.name or "")})
        say(f"models listed by Vertex: {len(listed)}")
        for i in range(0, len(listed), 4):
            say("  " + "  ".join(listed[i : i + 4]))
        names += [n for n in listed if n not in names and "embedding" not in n and "image" not in n and "tts" not in n][:14]
    except Exception as error:  # noqa: BLE001
        say("model list: FAIL " + short_error(error))

    say("---------------- does each model answer? ----------------")
    with ThreadPoolExecutor(max_workers=6) as pool:
        results = list(pool.map(lambda n: try_model(client, n), names))
    for name, outcome, seconds in results:
        say(f"  {name:<30} {seconds:5.1f}s  {outcome}"[:100])

    working = [name for name, outcome, _ in results if outcome.startswith("OK")]
    if working:
        feature_checks(client, working[0])
        if len(working) > 1 and "flash" in " ".join(working):
            fast = next((n for n in working if "flash" in n), None)
            if fast and fast != working[0]:
                say(f"(a fast model also answered: {fast})")
    else:
        say("No model answered: send this picture.")

    out = Path(os.environ.get("LOCALAPPDATA", ".")) / "AdiLabsProbe" / "probe3_gemini.txt"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(LINES), encoding="utf-8")
    say(f"Saved: {out}")


if __name__ == "__main__":
    main()
