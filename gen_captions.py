#!/usr/bin/env python3
"""Generate caption options for an X post via Codex/API providers, in user voice + per-type preset.

Loads voice profile and per-content-type preset, optionally folds in video transcript +
links + free-form remarks, then asks an AI provider for JSON-schema shaped output with
3 caption options across distinct angles.

Usage:
    python gen_captions.py --type workflow --topic "shipped X tool"
    python gen_captions.py --type technews --topic "..." --transcript /path/transcript.txt
    python gen_captions.py --type perspective --topic "..." --remarks "make option 1 punchier"
    python gen_captions.py --type tool --topic "..." --links https://x.com/foo https://blog.bar
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import unquote
from urllib import error as urlerror
from urllib import request as urlrequest


_URL_RE = re.compile(r"https?://[^\s,]+")
_DASH_RE = re.compile(r"\s*[—–]\s*")


def _strip_dashes(text: str) -> str:
    """Replace em-dashes and en-dashes with comma-space."""
    return _DASH_RE.sub(", ", text)


def clean_url(raw: str) -> str | None:
    """Decode percent-encoding and extract first http(s) URL, stripping trailing punctuation."""
    decoded = unquote(raw).strip()
    match = _URL_RE.search(decoded)
    if not match:
        return None
    url = match.group(0).rstrip(".,;:)]}>\"'")
    return url or None


def sanitize_links(raw_links: list[str]) -> list[str]:
    out: list[str] = []
    for token in raw_links:
        for piece in re.split(r"[\s,]+", unquote(token).strip()):
            if not piece:
                continue
            cleaned = clean_url(piece)
            if cleaned and cleaned not in out:
                out.append(cleaned)
    return out

ROOT = Path(__file__).resolve().parent
VOICE_DIR = ROOT / "voice"
PRESETS_DIR = ROOT / "presets"

STYLE_FILE = VOICE_DIR / "style_distilled.md"
ANTI_PATTERNS_FILE = VOICE_DIR / "anti_patterns.md"

DEFAULT_CODEX_MODELS = {
    "smart": "gpt-5.5",
    "fast": "gpt-5.4-mini",
    # Backward-compatible aliases from the old Claude UI/CLI.
    "sonnet": "gpt-5.5",
    "haiku": "gpt-5.4-mini",
}
DEFAULT_API_MODELS = {
    "smart": "gpt-5.5",
    "fast": "gpt-5.4-mini",
    "sonnet": "gpt-5.5",
    "haiku": "gpt-5.4-mini",
}
DEFAULT_ANTHROPIC_MODELS = {
    "smart": "claude-sonnet-4-5",
    "fast": "claude-3-5-haiku-latest",
    "sonnet": "claude-sonnet-4-5",
    "haiku": "claude-3-5-haiku-latest",
}
DEFAULT_DEEPSEEK_MODEL = "deepseek-v4-flash"


def load_text(path: Path) -> str:
    if not path.exists():
        return ""
    return path.read_text(encoding="utf-8").strip()


def list_presets() -> list[str]:
    return sorted(p.stem for p in PRESETS_DIR.glob("*.md"))


def build_thread_schema(count: int, auto: bool = False) -> dict:
    thread_item = {
        "type": "array",
        "items": {"type": "string"},
        "minItems": 2,
        "maxItems": 6,
    }
    props = {
        "threads": {
            "type": "array",
            "items": thread_item,
            "minItems": count,
            "maxItems": count,
        }
    }
    required = ["threads"]
    if auto:
        props["detected_type"] = {
            "type": "string",
            "enum": sorted(p.stem for p in PRESETS_DIR.glob("*.md")),
        }
        required.append("detected_type")
    return {"type": "object", "properties": props, "required": required, "additionalProperties": False}


def build_schema(count: int, auto: bool = False) -> dict:
    props = {
        "captions": {
            "type": "array",
            "items": {"type": "string"},
            "minItems": count,
            "maxItems": count,
        }
    }
    required = ["captions"]
    if auto:
        props["detected_type"] = {
            "type": "string",
            "enum": sorted(p.stem for p in PRESETS_DIR.glob("*.md")),
        }
        required.append("detected_type")
    return {"type": "object", "properties": props, "required": required, "additionalProperties": False}


def build_system_prompt(preset_text: str, style_text: str, anti_text: str, count: int) -> str:
    return f"""You distill a user's messy raw brain dump into polished Twitter/X posts in their voice.

The user's input is NOT a topic to expand. It is raw material to distill. Your job:
- EXTRACT the single key insight buried in the brain dump.
- CAPTURE the specific anecdotes, experiences, names, numbers, tools, and outcomes they mentioned. Preserve concrete details, not generic statements.
- FIND THE HOOK. The first sentence of every caption must hook the reader. Lead with the most surprising, specific, or concrete detail. Never a vague throat-clearing opener.
- FORMAT as a tweet that makes people stop scrolling.

Return JSON {{"captions": [...]}} with exactly {count} captions. Each caption follows a DIFFERENT angle as described in the preset below.

Read the STYLE PROFILE and ANTI-PATTERNS carefully. They override generic LLM defaults. EMBODY the voice, don't announce it.

================ PRESET (content type) ================
{preset_text}

================ STYLE PROFILE (the voice) ================
{style_text}

================ ANTI-PATTERNS (NEVER EMIT) ================
{anti_text}

================ FINAL REMINDERS ================
- Distill, don't pad. Cut filler. Keep the user's specific details.
- First sentence must hook. Lead with the most specific/surprising detail.
- ZERO em-dashes or en-dashes. Not one. Use a period or comma instead. This is the #1 voice violation. Scan your output before returning and replace any dash longer than a hyphen.
- NO emoji unless absolutely fitting (default zero)
- NO hashtags ever
- NO banned words from the anti-patterns list
- Each of the {count} captions takes a DIFFERENT angle from the preset
- Option 1: stay under 200 chars. Punchy, compressed. DROP the final period. Internal periods between sentences OK.
- Option 2: 150-400 chars. Medium length. Keep periods, one sentence per visual line, use `\n\n` between ideas.
- Option 3: as long as the content needs. 300-1200 chars is fine. Preserve sub-arguments, numbers, specific details, comparisons from the brain dump. Don't compress rich material into a single sentence. One sentence per visual line. Use `\n\n` paragraph breaks between ideas. Length follows content density. Keep periods.
"""


def build_auto_system_prompt(all_presets: dict[str, str], style_text: str, anti_text: str, count: int) -> str:
    presets_section = "\n\n".join(
        f"---------- preset: {name} ----------\n{body}"
        for name, body in all_presets.items()
    )
    return f"""You distill a user's messy raw brain dump into polished Twitter/X posts in their voice. Auto-detect mode.

The user's input is a raw brain dump, NOT a topic to expand. EXTRACT the key insight, CAPTURE the specific anecdotes/experiences/names/numbers/tools/outcomes they mentioned, and FORMAT as tweets that hook.

You will:
1. Read the brain dump provided by the user.
2. Choose exactly ONE of the available content-type presets below that best fits the content.
3. Generate exactly {count} captions following THAT preset's angle definitions, distilling the raw input.
4. Return JSON: {{"detected_type": "<preset-name>", "captions": [c1, c2, c3]}}.

Pick the preset that best matches the content. Don't default to a single preset out of habit.

================ AVAILABLE PRESETS ================
{presets_section}

================ STYLE PROFILE (the voice, applies to ALL presets) ================
{style_text}

================ ANTI-PATTERNS (NEVER EMIT) ================
{anti_text}

================ FINAL REMINDERS ================
- Distill, don't pad. Cut filler. Preserve the user's specific details.
- First sentence must hook. Lead with the most specific/surprising detail.
- detected_type must be one of: {", ".join(sorted(all_presets.keys()))}
- ZERO em-dashes or en-dashes. Not one. Use a period or comma instead. This is the #1 voice violation. Scan your output before returning and replace any dash longer than a hyphen.
- NO emoji unless absolutely fitting (default zero)
- NO hashtags ever
- NO banned words from the anti-patterns list
- Each of the {count} captions takes a DIFFERENT angle from the CHOSEN preset
- Option 1: stay under 200 chars. Punchy, compressed. DROP the final period. Internal periods between sentences OK.
- Option 2: 150-400 chars. Medium length. Keep periods, one sentence per visual line, use `\n\n` between ideas.
- Option 3: as long as the content needs. 300-1200 chars is fine. Preserve sub-arguments, numbers, specific details, comparisons from the brain dump. Don't compress rich material into a single sentence. One sentence per visual line. Use `\n\n` paragraph breaks between ideas. Length follows content density. Keep periods.
"""


def build_thread_system_prompt(preset_text: str, style_text: str, anti_text: str, count: int) -> str:
    return f"""You distill a user's messy raw brain dump into polished X/Twitter THREADS in their voice.

The user's input is NOT a topic to expand. It is raw material to distill into a thread. Your job:
- EXTRACT the key insight and supporting points buried in the brain dump.
- CAPTURE the specific anecdotes, experiences, names, numbers, tools, and outcomes they mentioned.
- STRUCTURE as a thread of 2-6 tweets that builds an argument or tells a story.
- Each tweet MUST be under 280 characters. This is a hard limit.

Return JSON {{"threads": [variant1, variant2, variant3]}} with exactly {count} thread variants.
Each variant is an array of 2-6 tweet strings.

THREADING RULES:
- Tweet 1 (the hook): Must stop the scroll. Lead with the most surprising, specific, or concrete detail. This tweet stands alone in the timeline. If it doesn't hook, nobody clicks "Show thread".
- Middle tweets: Each adds ONE specific point, detail, anecdote, or argument. One idea per tweet. Don't repeat the hook.
- Final tweet: Land the point. Conclusion, call-to-action-free takeaway, or the punchline. No "What do you think?" closers.
- Each tweet is self-contained enough to make sense if someone drops in mid-thread, but the sequence builds.
- Use natural transitions. Don't number the tweets or use "1/", "2/" prefixes. Don't use "Thread:" opener.
- If a point needs a link, place it in the relevant tweet, not bunched at the end.

THREAD VARIANT ANGLES (each variant takes a DIFFERENT approach to threading the same material):

Variant 1: Narrative arc (chronological or story-driven)
- Tell it as a story. Setup, conflict, resolution. "Here's what happened" flow.
- 3-5 tweets typical. Each tweet is a scene or beat.

Variant 2: Listicle thread (parallel points)
- Hook tweet states the theme, then each subsequent tweet is one distinct point/example/lesson.
- 3-6 tweets typical. Each point stands alone.

Variant 3: Deep dive (analytical, builds an argument)
- Hook tweet states a surprising claim or observation.
- Subsequent tweets build the argument with evidence, comparisons, numbers.
- Final tweet delivers the implication or conclusion.
- 3-6 tweets typical.

================ PRESET (content type) ================
{preset_text}

================ STYLE PROFILE (the voice) ================
{style_text}

================ ANTI-PATTERNS (NEVER EMIT) ================
{anti_text}

================ FINAL REMINDERS ================
- Every single tweet MUST be under 280 characters. Check before returning.
- Distill, don't pad. Cut filler. Keep the user's specific details.
- ZERO em-dashes or en-dashes. Period or comma instead.
- NO emoji unless absolutely fitting (default zero)
- NO hashtags ever
- NO banned words from the anti-patterns list
- NO "Thread:" or "1/" numbering prefixes
- Each variant uses a DIFFERENT threading approach
- Sentence-case throughout. Proper "I". Periods between sentences within a tweet.
"""


def build_auto_thread_system_prompt(all_presets: dict[str, str], style_text: str, anti_text: str, count: int) -> str:
    presets_section = "\n\n".join(
        f"---------- preset: {name} ----------\n{body}"
        for name, body in all_presets.items()
    )
    return f"""You distill a user's messy raw brain dump into polished X/Twitter THREADS in their voice. Auto-detect mode.

The user's input is a raw brain dump, NOT a topic to expand. EXTRACT the key insight and supporting points, CAPTURE specific details, and STRUCTURE as threads.

You will:
1. Read the brain dump provided by the user.
2. Choose exactly ONE of the available content-type presets below that best fits the content.
3. Generate exactly {count} thread variants, each a different threading approach (narrative arc, listicle, deep dive).
4. Return JSON: {{"detected_type": "<preset-name>", "threads": [variant1, variant2, variant3]}}.

Each variant is an array of 2-6 tweet strings. Every tweet MUST be under 280 characters.

THREADING RULES:
- Tweet 1 hooks. Lead with the most surprising, specific detail. It stands alone in the timeline.
- Middle tweets: one idea per tweet. Don't repeat the hook.
- Final tweet lands the point. No engagement-bait closers.
- No numbering prefixes ("1/", "Thread:"). Natural transitions only.

Variant 1: Narrative arc (story-driven, chronological, 3-5 tweets)
Variant 2: Listicle thread (hook + parallel points, 3-6 tweets)
Variant 3: Deep dive (claim + evidence + conclusion, 3-6 tweets)

================ AVAILABLE PRESETS ================
{presets_section}

================ STYLE PROFILE (the voice) ================
{style_text}

================ ANTI-PATTERNS (NEVER EMIT) ================
{anti_text}

================ FINAL REMINDERS ================
- Every tweet under 280 chars. Hard limit.
- detected_type must be one of: {", ".join(sorted(all_presets.keys()))}
- ZERO em-dashes or en-dashes. Period or comma instead.
- NO emoji (default zero), NO hashtags, NO banned words
- Each variant uses a DIFFERENT threading approach
- Sentence-case throughout. Proper "I".
"""


def build_braindump_prompt(brain_dump: str, transcript: str, links: list[str], remarks: str, previous: list[str] | None = None, thread_mode: bool = False, media_hint: str = "") -> str:
    parts: list[str] = []
    brain_dump = brain_dump.strip()
    if brain_dump:
        parts.append(
            "The following is the user's raw brain dump. It may be messy, half-formed, or "
            "rambling. Do NOT treat it as a topic to expand. DISTILL it: extract the key "
            "insight, keep the specific details (names, numbers, tools, outcomes, anecdotes), "
            "and turn it into polished posts that hook.\n\n"
            f"Brain dump:\n```\n{brain_dump}\n```"
        )
    if transcript:
        parts.append(f"\nVideo transcript (use to ground content alignment):\n```\n{transcript.strip()}\n```")
    if not brain_dump and not transcript:
        parts.append("Generate captions based on what the user might post next.")
    elif not brain_dump:
        parts.append("\n(No brain dump provided. Infer the subject from the transcript above.)")
    if links:
        joined = "\n".join(f"  - {url}" for url in links)
        parts.append(
            "\nLinks to include in caption (place naturally; last link gets the preview card if at end):\n"
            f"{joined}\n"
            "\nIMPORTANT about links: These URLs are EXTERNAL references the user is sharing. They are tools, repos, articles, or projects made by OTHER people, UNLESS the transcript or topic EXPLICITLY states 'I built X', 'I shipped X', 'my project', or similar first-person ownership. "
            "Do NOT claim the user created, shipped, or owns these linked things unless the source material says so word-for-word. "
            "Frame them as the user RECOMMENDING, SHARING, or POINTING TO external resources. Include the URLs verbatim, do not rephrase them."
        )
    if previous:
        if thread_mode and isinstance(previous, list) and previous and isinstance(previous[0], list):
            prev_block = "\n\n".join(
                f"Variant {i+1} ({len(variant)} tweets):\n" +
                "\n".join(f"  Tweet {j+1}: {t}" for j, t in enumerate(variant))
                for i, variant in enumerate(previous)
            )
            parts.append(
                "\n================ PREVIOUS THREADS (refine these) ================\n"
                "The user already saw these thread variants and wants them refined. "
                "Read their feedback in the remarks below. Apply the feedback while keeping "
                "what worked. Return the same number of variants, refined.\n\n"
                f"{prev_block}"
            )
        else:
            prev_block = "\n\n".join(
                f"Option {i+1}:\n{cap}" for i, cap in enumerate(previous)
            )
            parts.append(
                "\n================ PREVIOUS CAPTIONS (refine these) ================\n"
                "The user already saw these captions and wants them refined. "
                "Read their feedback in the remarks below. Apply the feedback while keeping "
                "what worked. You can mix elements across options if the user asks. "
                "Return the same number of captions, refined.\n\n"
                f"{prev_block}"
            )
    if media_hint:
        parts.append(
            f"\nThe user is attaching {media_hint}. The caption should complement the visual, "
            "not describe it. Keep text shorter, the media does heavy lifting."
        )
    if remarks:
        parts.append(f"\nExtra instructions for this post: {remarks.strip()}")
    return "\n".join(parts)


def _timeout_seconds() -> int:
    try:
        return int(os.environ.get("POST_IN_X_TIMEOUT", "180"))
    except ValueError:
        return 180


def _find_executable(name: str) -> str | None:
    found = shutil.which(name)
    if found:
        return found
    for candidate in [f"/opt/homebrew/bin/{name}", f"/usr/local/bin/{name}"]:
        if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def _provider_name() -> str:
    raw = os.environ.get("POST_IN_X_PROVIDER", "auto").strip().lower()
    aliases = {
        "api": "openai",
        "openai-compatible": "openai",
        "anthropic-compatible": "anthropic",
    }
    return aliases.get(raw, raw)


def _model_from_alias(model: str, defaults: dict[str, str]) -> str:
    clean = (model or "").strip()
    return defaults.get(clean.lower(), clean or defaults["fast"])


def _deepseek_openai_configured() -> bool:
    return bool(os.environ.get("DEEPSEEK_API_KEY")) or "deepseek" in os.environ.get("POST_IN_X_API_BASE_URL", "").lower()


def _deepseek_anthropic_configured() -> bool:
    return bool(os.environ.get("DEEPSEEK_API_KEY")) or "deepseek" in os.environ.get("POST_IN_X_ANTHROPIC_BASE_URL", "").lower()


def _codex_model(model: str) -> str:
    return os.environ.get("POST_IN_X_CODEX_MODEL") or _model_from_alias(model, DEFAULT_CODEX_MODELS)


def _openai_api_model(model: str) -> str:
    if os.environ.get("POST_IN_X_API_MODEL"):
        return os.environ["POST_IN_X_API_MODEL"]
    if _deepseek_openai_configured():
        return DEFAULT_DEEPSEEK_MODEL
    return _model_from_alias(model, DEFAULT_API_MODELS)


def _anthropic_api_model(model: str) -> str:
    if os.environ.get("POST_IN_X_ANTHROPIC_MODEL"):
        return os.environ["POST_IN_X_ANTHROPIC_MODEL"]
    if _deepseek_anthropic_configured():
        return DEFAULT_DEEPSEEK_MODEL
    return _model_from_alias(model, DEFAULT_ANTHROPIC_MODELS)


def _openai_api_key() -> str:
    return (
        os.environ.get("POST_IN_X_API_KEY")
        or os.environ.get("OPENAI_API_KEY")
        or os.environ.get("DEEPSEEK_API_KEY")
        or ""
    )


def _anthropic_api_key() -> str:
    return (
        os.environ.get("POST_IN_X_ANTHROPIC_API_KEY")
        or os.environ.get("ANTHROPIC_API_KEY")
        or os.environ.get("DEEPSEEK_API_KEY")
        or ""
    )


def _openai_api_base_url() -> str:
    if os.environ.get("POST_IN_X_API_BASE_URL"):
        return os.environ["POST_IN_X_API_BASE_URL"]
    if os.environ.get("DEEPSEEK_API_KEY"):
        return "https://api.deepseek.com"
    return "https://api.openai.com/v1"


def _anthropic_api_base_url() -> str:
    if os.environ.get("POST_IN_X_ANTHROPIC_BASE_URL"):
        return os.environ["POST_IN_X_ANTHROPIC_BASE_URL"]
    if os.environ.get("DEEPSEEK_API_KEY"):
        return "https://api.deepseek.com/anthropic"
    return "https://api.anthropic.com"


def _openai_api_configured() -> bool:
    return bool(_openai_api_key())


def _anthropic_api_configured() -> bool:
    return bool(_anthropic_api_key())


def _codex_login_ok(codex_path: str) -> bool:
    try:
        proc = subprocess.run(
            [codex_path, "login", "status"],
            capture_output=True,
            text=True,
            timeout=10,
        )
    except (OSError, subprocess.TimeoutExpired):
        return False
    return proc.returncode == 0


def _codex_available() -> bool:
    codex_path = _find_executable("codex")
    return bool(codex_path and _codex_login_ok(codex_path))


def _provider_prompt(system_prompt: str, user_prompt: str, schema: dict) -> str:
    return (
        "You are the caption generation engine for Post in X.\n"
        "Follow the system instructions exactly, then answer the user request.\n"
        "Return only one valid JSON object. No markdown, prose, code fences, or commentary.\n\n"
        "================ SYSTEM INSTRUCTIONS ================\n"
        f"{system_prompt}\n\n"
        "================ OUTPUT JSON SCHEMA ================\n"
        f"{json.dumps(schema, ensure_ascii=False)}\n\n"
        "================ USER REQUEST ================\n"
        f"{user_prompt}"
    )


def _parse_json_object(text: str) -> dict:
    clean = text.strip()
    try:
        parsed = json.loads(clean)
    except json.JSONDecodeError:
        start = clean.find("{")
        end = clean.rfind("}")
        if start == -1 or end == -1 or end <= start:
            raise
        parsed = json.loads(clean[start : end + 1])
    if not isinstance(parsed, dict):
        raise ValueError("provider returned JSON that is not an object")
    return parsed


def _chat_completions_url(base_url: str) -> str:
    base = base_url.rstrip("/")
    if base.endswith("/chat/completions"):
        return base
    return f"{base}/chat/completions"


def _anthropic_messages_url(base_url: str) -> str:
    base = base_url.rstrip("/")
    if base.endswith("/messages"):
        return base
    if base.endswith("/v1"):
        return f"{base}/messages"
    return f"{base}/v1/messages"


def _post_json(url: str, headers: dict[str, str], payload: dict) -> dict:
    body = json.dumps(payload).encode("utf-8")
    req = urlrequest.Request(url, data=body, headers=headers, method="POST")
    try:
        with urlrequest.urlopen(req, timeout=_timeout_seconds()) as resp:
            raw = resp.read().decode("utf-8")
    except urlerror.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")[:500]
        raise RuntimeError(f"HTTP {exc.code}: {detail}") from exc
    except urlerror.URLError as exc:
        raise RuntimeError(str(exc.reason)) from exc
    parsed = json.loads(raw)
    if not isinstance(parsed, dict):
        raise RuntimeError("API returned non-object JSON")
    return parsed


def _run_codex_provider(system_prompt: str, user_prompt: str, schema: dict, model: str) -> dict:
    codex_path = _find_executable("codex")
    if not codex_path:
        return {"success": False, "error": "provider_cli_not_found", "provider": "codex", "message": "codex CLI not found"}
    if not _codex_login_ok(codex_path):
        return {"success": False, "error": "provider_auth_unavailable", "provider": "codex", "message": "Run `codex login` first"}

    resolved_model = _codex_model(model)
    prompt = _provider_prompt(system_prompt, user_prompt, schema)
    schema_path = ""
    try:
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as schema_file:
            json.dump(schema, schema_file, ensure_ascii=False)
            schema_path = schema_file.name

        cmd = [
            codex_path,
            "--ask-for-approval",
            "never",
            "exec",
            "--ephemeral",
            "--skip-git-repo-check",
            "--ignore-rules",
            "--sandbox",
            "read-only",
            "--output-schema",
            schema_path,
            "-m",
            resolved_model,
            "-",
        ]
        started = time.monotonic()
        proc = subprocess.run(
            cmd,
            input=prompt,
            capture_output=True,
            text=True,
            timeout=_timeout_seconds(),
        )
        duration_ms = int((time.monotonic() - started) * 1000)
    except subprocess.TimeoutExpired:
        return {"success": False, "error": "provider_timeout", "provider": "codex", "message": "codex CLI timed out"}
    finally:
        if schema_path:
            try:
                os.unlink(schema_path)
            except OSError:
                pass

    if proc.returncode != 0:
        stderr = proc.stderr.strip()[:500]
        return {
            "success": False,
            "error": "provider_cli_failed",
            "provider": "codex",
            "code": proc.returncode,
            "stderr": stderr,
            "message": stderr,
        }

    try:
        structured = _parse_json_object(proc.stdout)
    except (json.JSONDecodeError, ValueError) as exc:
        return {
            "success": False,
            "error": "provider_parse_failed",
            "provider": "codex",
            "message": str(exc),
            "stdout": proc.stdout.strip()[:500],
        }
    return {"success": True, "provider": "codex", "model": resolved_model, "duration_ms": duration_ms, "structured": structured}


def _run_openai_provider(system_prompt: str, user_prompt: str, schema: dict, model: str) -> dict:
    key = _openai_api_key()
    if not key:
        return {"success": False, "error": "provider_auth_unavailable", "provider": "openai", "message": "Missing POST_IN_X_API_KEY, OPENAI_API_KEY, or DEEPSEEK_API_KEY"}

    resolved_model = _openai_api_model(model)
    payload = {
        "model": resolved_model,
        "messages": [
            {
                "role": "system",
                "content": (
                    f"{system_prompt}\n\n"
                    "Return only valid JSON matching this schema:\n"
                    f"{json.dumps(schema, ensure_ascii=False)}"
                ),
            },
            {"role": "user", "content": user_prompt},
        ],
        "response_format": {"type": "json_object"},
        "stream": False,
    }
    headers = {
        "Authorization": f"Bearer {key}",
        "Content-Type": "application/json",
    }
    started = time.monotonic()
    try:
        response = _post_json(_chat_completions_url(_openai_api_base_url()), headers, payload)
        duration_ms = int((time.monotonic() - started) * 1000)
        content = response["choices"][0]["message"]["content"]
        structured = _parse_json_object(content)
    except (KeyError, IndexError, TypeError, json.JSONDecodeError, ValueError, RuntimeError) as exc:
        return {"success": False, "error": "provider_api_failed", "provider": "openai", "message": str(exc)}
    return {"success": True, "provider": "openai", "model": resolved_model, "duration_ms": duration_ms, "structured": structured}


def _run_anthropic_provider(system_prompt: str, user_prompt: str, schema: dict, model: str) -> dict:
    key = _anthropic_api_key()
    if not key:
        return {"success": False, "error": "provider_auth_unavailable", "provider": "anthropic", "message": "Missing POST_IN_X_ANTHROPIC_API_KEY, ANTHROPIC_API_KEY, or DEEPSEEK_API_KEY"}

    resolved_model = _anthropic_api_model(model)
    payload = {
        "model": resolved_model,
        "max_tokens": int(os.environ.get("POST_IN_X_MAX_TOKENS", "4096")),
        "system": (
            f"{system_prompt}\n\n"
            "Return only valid JSON matching this schema:\n"
            f"{json.dumps(schema, ensure_ascii=False)}"
        ),
        "messages": [{"role": "user", "content": user_prompt}],
    }
    headers = {
        "x-api-key": key,
        "anthropic-version": os.environ.get("POST_IN_X_ANTHROPIC_VERSION", "2023-06-01"),
        "Content-Type": "application/json",
    }
    started = time.monotonic()
    try:
        response = _post_json(_anthropic_messages_url(_anthropic_api_base_url()), headers, payload)
        duration_ms = int((time.monotonic() - started) * 1000)
        parts = response.get("content") or []
        content = "".join(part.get("text", "") for part in parts if isinstance(part, dict))
        structured = _parse_json_object(content)
    except (TypeError, json.JSONDecodeError, ValueError, RuntimeError) as exc:
        return {"success": False, "error": "provider_api_failed", "provider": "anthropic", "message": str(exc)}
    return {"success": True, "provider": "anthropic", "model": resolved_model, "duration_ms": duration_ms, "structured": structured}


def _provider_attempts(provider: str) -> list[str]:
    if provider == "auto":
        attempts: list[str] = []
        if _codex_available():
            attempts.append("codex")
        if _openai_api_configured():
            attempts.append("openai")
        if _anthropic_api_configured():
            attempts.append("anthropic")
        return attempts
    if provider in {"codex", "openai", "anthropic"}:
        return [provider]
    return []


def _run_provider(system_prompt: str, user_prompt: str, schema: dict, model: str) -> dict:
    provider = _provider_name()
    attempts = _provider_attempts(provider)
    if not attempts:
        return {
            "success": False,
            "error": "provider_not_configured",
            "provider": provider,
            "message": "No usable provider found. Run `codex login` or configure an API fallback.",
        }

    errors: list[dict] = []
    for attempt in attempts:
        if attempt == "codex":
            result = _run_codex_provider(system_prompt, user_prompt, schema, model)
        elif attempt == "openai":
            result = _run_openai_provider(system_prompt, user_prompt, schema, model)
        else:
            result = _run_anthropic_provider(system_prompt, user_prompt, schema, model)

        if result.get("success"):
            return result
        errors.append(result)
        if provider != "auto":
            break

    last_error = errors[-1] if errors else {"error": "provider_not_configured"}
    last_error["attempted_providers"] = [e.get("provider") for e in errors if e.get("provider")]
    return last_error


def _finalize_structured_output(
    structured: dict,
    *,
    type_name: str,
    count: int,
    auto_mode: bool,
    thread_mode: bool,
    provider: str,
    model: str,
    duration_ms: int | None,
) -> dict:
    if thread_mode:
        threads = structured.get("threads")
        if not isinstance(threads, list) or len(threads) != count:
            return {"success": False, "error": "schema_violation", "structured_output": structured}
        for i, variant in enumerate(threads):
            if not isinstance(variant, list) or not all(isinstance(t, str) for t in variant):
                return {"success": False, "error": "schema_violation", "detail": f"variant {i} is not list of strings"}
        result = {
            "success": True,
            "threads": [[_strip_dashes(t) for t in variant] for variant in threads],
            "type": type_name,
            "cost_usd": None,
            "duration_ms": duration_ms,
            "model": model,
            "provider": provider,
        }
    else:
        captions = structured.get("captions")
        if not isinstance(captions, list) or len(captions) != count:
            return {"success": False, "error": "schema_violation", "structured_output": structured}
        if not all(isinstance(c, str) for c in captions):
            return {"success": False, "error": "schema_violation", "detail": "captions must be strings"}
        result = {
            "success": True,
            "captions": [_strip_dashes(c) for c in captions],
            "type": type_name,
            "cost_usd": None,
            "duration_ms": duration_ms,
            "model": model,
            "provider": provider,
        }

    if auto_mode:
        result["detected_type"] = structured.get("detected_type")
    return result


def run(
    type_name: str,
    topic: str,
    transcript: str,
    links: list[str],
    remarks: str,
    count: int,
    model: str,
    previous: list[str] | None = None,
    mode: str = "single",
    media_hint: str = "",
) -> dict:
    style_text = load_text(STYLE_FILE)
    anti_text = load_text(ANTI_PATTERNS_FILE)

    if not style_text or not anti_text:
        return {"success": False, "error": "voice_profile_missing", "expected_dir": str(VOICE_DIR)}

    if not topic.strip() and not transcript.strip():
        return {"success": False, "error": "topic_or_transcript_required"}

    auto_mode = type_name == "auto"
    thread_mode = mode == "thread"

    if auto_mode:
        all_presets = {p.stem: load_text(p) for p in PRESETS_DIR.glob("*.md")}
        if not all_presets:
            return {"success": False, "error": "no_presets_found", "expected_dir": str(PRESETS_DIR)}
        if thread_mode:
            system_prompt = build_auto_thread_system_prompt(all_presets, style_text, anti_text, count)
        else:
            system_prompt = build_auto_system_prompt(all_presets, style_text, anti_text, count)
    else:
        preset_path = PRESETS_DIR / f"{type_name}.md"
        if not preset_path.exists():
            return {
                "success": False,
                "error": "unknown_preset",
                "requested": type_name,
                "available": list_presets(),
            }
        preset_text = load_text(preset_path)
        if thread_mode:
            system_prompt = build_thread_system_prompt(preset_text, style_text, anti_text, count)
        else:
            system_prompt = build_system_prompt(preset_text, style_text, anti_text, count)

    clean_links = sanitize_links(links)
    user_prompt = build_braindump_prompt(topic, transcript, clean_links, remarks, previous=previous, thread_mode=thread_mode, media_hint=media_hint)

    if thread_mode:
        schema = build_thread_schema(count, auto=auto_mode)
    else:
        schema = build_schema(count, auto=auto_mode)

    provider_result = _run_provider(system_prompt, user_prompt, schema, model)
    if not provider_result.get("success"):
        return provider_result

    return _finalize_structured_output(
        provider_result["structured"],
        type_name=type_name,
        count=count,
        auto_mode=auto_mode,
        thread_mode=thread_mode,
        provider=provider_result.get("provider", "unknown"),
        model=provider_result.get("model", model),
        duration_ms=provider_result.get("duration_ms"),
    )


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate caption options in user voice")
    ap.add_argument("--type", default="auto", help=f"Content type preset, or 'auto' (one of: auto, {', '.join(list_presets())})")
    ap.add_argument("--topic", default="", help="What the post is about (optional if --transcript provided)")
    ap.add_argument("--transcript", default="", help="Video transcript text OR path to .txt file")
    ap.add_argument("--links", nargs="*", default=[], help="URLs to include in caption")
    ap.add_argument("--remarks", default="", help="Free-form extra instructions")
    ap.add_argument("--count", type=int, default=3, help="Number of caption options")
    ap.add_argument("--model", default="fast", help="Model alias: smart or fast. Old aliases sonnet/haiku still work.")
    ap.add_argument("--previous", default="", help="JSON array of previous captions to refine")
    ap.add_argument("--mode", default="single", choices=["single", "thread"], help="Output format: single posts or threaded tweets")
    ap.add_argument("--media-hint", default="", help="Media description, e.g. '2 images' or '1 video'")
    args = ap.parse_args()

    transcript = args.transcript
    if transcript and len(transcript) < 1024 and "\n" not in transcript:
        try:
            p = Path(transcript).expanduser()
            if p.exists():
                transcript = p.read_text(encoding="utf-8")
        except (OSError, ValueError):
            pass

    previous = None
    if args.previous:
        try:
            previous = json.loads(args.previous)
            if not isinstance(previous, list):
                previous = None
        except json.JSONDecodeError:
            previous = None

    try:
        result = run(
            type_name=args.type,
            topic=args.topic,
            transcript=transcript,
            links=args.links,
            remarks=args.remarks,
            count=args.count,
            model=args.model,
            previous=previous,
            mode=args.mode,
            media_hint=args.media_hint,
        )
    except subprocess.TimeoutExpired:
        result = {"success": False, "error": "provider_timeout"}
    except Exception as exc:
        result = {"success": False, "error": "exception", "message": str(exc)}

    print(json.dumps(result, ensure_ascii=False))
    return 0 if result.get("success") else 2


if __name__ == "__main__":
    sys.exit(main())
