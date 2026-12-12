#!/usr/bin/env python3
"""Write one portable transcript note per harness to Notion.

Each note is harness-only, carries its conversations in full as code blocks, and
is never updated after creation. The caller passes a data directory containing
only the batch to publish, so a later batch becomes a new note instead of
duplicating or overwriting an earlier one.
"""

from __future__ import annotations

import glob
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

DATA_SOURCE_ID = "6f54c337-6067-826a-af75-87fcec5ac19a"
NOTEBOOK_ID = "4334c337-6067-8001-8b3a-c673d30c62f5"
API = "https://api.notion.com/v1"
LABELS = {
    "claude_code": "Claude Code",
    "opencode": "OpenCode",
    "omp": "OMP",
    "pi": "Pi",
}
MAX_RICH = 2000
MAX_BLOCK_CHARS = 8000
BATCH = 25


def token() -> str:
    value = os.environ.get("NOTION_API_TOKEN", "").strip()
    if value:
        return value
    try:
        return subprocess.check_output(
            ["pass", "agents/NOTION_API_TOKEN"], text=True
        ).strip()
    except (OSError, subprocess.CalledProcessError) as exc:
        raise SystemExit("NOTION_API_TOKEN is not set and pass lookup failed") from exc


def request(api_token: str, method: str, path: str, body: dict | None = None) -> dict:
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        f"{API}/{path}",
        data=data,
        method=method,
        headers={
            "Authorization": f"Bearer {api_token}",
            "Notion-Version": "2025-09-03",
            "Content-Type": "application/json",
        },
    )
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=90) as response:
                return json.loads(response.read().decode())
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")
            if exc.code == 429:
                time.sleep(float(exc.headers.get("Retry-After", "2")))
                continue
            if 500 <= exc.code < 600 and attempt < 3:
                time.sleep(2**attempt)
                continue
            raise SystemExit(
                f"Notion {method} /{path} failed {exc.code}: {detail[:300]}"
            ) from exc
    raise SystemExit(f"Notion {method} /{path} failed after retries")


def rich(text: str, bold: bool = False) -> list[dict]:
    text = text or " "
    chunks = [text[i : i + MAX_RICH] for i in range(0, len(text), MAX_RICH)] or [" "]
    return [
        {"type": "text", "text": {"content": chunk}, "annotations": {"bold": bold}}
        for chunk in chunks[:100]
    ]


def paragraph(text: str, bold: bool = False) -> dict:
    return {
        "object": "block",
        "type": "paragraph",
        "paragraph": {"rich_text": rich(text, bold)},
    }


def bullet(text: str) -> dict:
    return {
        "object": "block",
        "type": "bulleted_list_item",
        "bulleted_list_item": {"rich_text": rich(text)},
    }


def heading(text: str, level: int = 2) -> dict:
    kind = f"heading_{level}"
    return {"object": "block", "type": kind, kind: {"rich_text": rich(text)}}


def code_block(text: str) -> dict:
    return {
        "object": "block",
        "type": "code",
        "code": {"rich_text": rich(text), "language": "plain text", "caption": []},
    }


def message_text(message: dict) -> str:
    content = message.get("content")
    if isinstance(content, str):
        text = content
    elif content is None:
        text = ""
    else:
        text = json.dumps(content, ensure_ascii=False)
    names = []
    for call in message.get("tool_calls") or []:
        if isinstance(call, dict):
            name = call.get("name") or (call.get("function") or {}).get("name")
            if name:
                names.append(str(name))
    if names:
        suffix = "Tool calls: " + ", ".join(names)
        text = f"{text}\n\n{suffix}" if text else suffix
    return text


def project_name(record: dict) -> str:
    for value in (
        record.get("project_path"),
        record.get("directory"),
        record.get("project_name"),
        record.get("project_id"),
    ):
        if value:
            name = str(value).rstrip("/").rsplit("/", 1)[-1]
            if name:
                return name[:60]
    return "unknown"


def load_conversations(data_dir: Path) -> dict[str, list[dict]]:
    grouped: dict[str, list[dict]] = {}
    root = data_dir / "extracted_data" if (data_dir / "extracted_data").is_dir() else data_dir
    for path in sorted(root.glob("*_conversations*.jsonl")):
        if path.name.startswith("ALL_CONVERSATIONS"):
            continue
        source = path.name.split("_conversations")[0]
        with path.open(encoding="utf-8") as handle:
            for line in handle:
                if not line.strip():
                    continue
                record = json.loads(line)
                grouped.setdefault(source, []).append(record)
    return grouped


def conversation_blocks(index: int, record: dict) -> list[dict]:
    messages = record.get("messages") or []
    project = project_name(record)
    session = str(record.get("session_id") or "unknown")
    blocks = [
        heading(f"{index}. {project} — {len(messages):,} messages", 3),
        paragraph(f"Session: {session}"),
    ]
    chunks: list[str] = []
    buffer = ""
    for number, message in enumerate(messages, start=1):
        role = message.get("role", "unknown")
        stamp = message.get("timestamp")
        label = f"{number}. {role}" + (f" · {stamp}" if stamp else "")
        text = message_text(message)
        piece = f"{label}\n{text}" if text else label
        if len(piece) > MAX_BLOCK_CHARS:
            if buffer:
                chunks.append(buffer)
                buffer = ""
            for start in range(0, len(piece), MAX_BLOCK_CHARS):
                chunks.append(piece[start : start + MAX_BLOCK_CHARS])
            continue
        candidate = f"{buffer}\n\n{piece}" if buffer else piece
        if len(candidate) > MAX_BLOCK_CHARS:
            chunks.append(buffer)
            buffer = piece
        else:
            buffer = candidate
    if buffer:
        chunks.append(buffer)
    blocks.extend(code_block(chunk) for chunk in chunks)
    return blocks


def page_blocks(
    source: str, records: list[dict], day: str, run_id: str
) -> tuple[str, str, list[dict]]:
    label = LABELS[source]
    conversations = len(records)
    messages = sum(len(record.get("messages") or []) for record in records)
    chars = sum(
        len(message_text(message))
        for record in records
        for message in record.get("messages") or []
    )
    batch = "initial batch" if run_id == "initial" else f"batch {run_id}"
    suffix = "" if run_id == "initial" else f" · {run_id}"
    title = (
        f"{day} extraction: {conversations:,} {label} conversations and "
        f"{messages:,} messages{suffix}"
    )
    about = (
        f"A portable {label}-only record of {conversations:,} conversations and "
        f"{messages:,} messages, extracted {day} ({batch})."
    )
    blocks = [
        paragraph("In one minute", bold=True),
        paragraph(
            f"The {day} {label} archive captured {conversations:,} conversations "
            f"and {messages:,} messages."
        ),
        bullet(f"Harness: {label} only; other harnesses are separate notes."),
        bullet(f"Transcript: {conversations:,} conversations, {messages:,} messages."),
        bullet("Portable: the conversations are in this note as code blocks."),
        heading("What this covers"),
        bullet(f"Run: {day} {batch}"),
        bullet(f"Source: {label}"),
        bullet(f"Size: {chars / 1024 / 1024:.1f} MiB of message content"),
        heading("Map / links"),
        bullet(f"{label}: {conversations:,} conversations, {messages:,} messages"),
        heading("Status"),
        bullet("Initial distillation batch." if run_id == "initial" else f"Batch {run_id}."),
        bullet("Harness-only note; no combined transcript."),
        paragraph("How to use this map", bold=True),
        paragraph(
            "Read the transcript below for the actual exchange. This note carries "
            f"only {label}; other harnesses are in their own notes."
        ),
        paragraph("Sources", bold=True),
        bullet(f"{label}, extracted {day}."),
        heading("Transcript"),
    ]
    for index, record in enumerate(records, start=1):
        blocks.extend(conversation_blocks(index, record))
    return title, about, blocks


def append_blocks(api_token: str, page_id: str, blocks: list[dict]) -> None:
    for start in range(0, len(blocks), BATCH):
        batch = blocks[start : start + BATCH]
        try:
            request(api_token, "PATCH", f"blocks/{page_id}/children", {"children": batch})
        except SystemExit as exc:
            if "413" not in str(exc) or len(batch) == 1:
                raise
            middle = len(batch) // 2
            append_blocks(api_token, page_id, batch[:middle])
            append_blocks(api_token, page_id, batch[middle:])


def main() -> int:
    if len(sys.argv) != 5:
        raise SystemExit(
            "usage: ai-session-notion.py <data-dir> <mapping-json> <day> <run-id>"
        )
    data_dir = Path(sys.argv[1])
    mapping_path = Path(sys.argv[2])
    day = sys.argv[3]
    run_id = sys.argv[4]
    grouped = load_conversations(data_dir)
    if not grouped:
        print("notion: no conversations to write")
        return 0

    api_token = token()
    mapping = json.loads(mapping_path.read_text()) if mapping_path.exists() else {}
    icon = {"type": "icon", "icon": {"name": "document", "color": "gray"}}

    for source in [key for key in LABELS if key in grouped]:
        records = grouped[source]
        key = f"{day}:{source}:{run_id}"
        if key in mapping:
            print(f"notion: {key} already exists; skip")
            continue
        title, about, blocks = page_blocks(source, records, day, run_id)
        properties = {
            "What it is": {"title": [{"type": "text", "text": {"content": title}}]},
            "Status": {"status": {"name": "Draft"}},
            "About": {"rich_text": [{"type": "text", "text": {"content": about}}]},
            "Notebook": {"relation": [{"id": NOTEBOOK_ID}]},
        }
        page = request(
            api_token,
            "POST",
            "pages",
            {
                "parent": {"type": "data_source_id", "data_source_id": DATA_SOURCE_ID},
                "icon": icon,
                "properties": properties,
            },
        )
        page_id = page["id"]
        mapping[key] = page_id
        mapping_path.parent.mkdir(parents=True, exist_ok=True)
        temporary = mapping_path.with_suffix(".tmp")
        temporary.write_text(json.dumps(mapping, indent=2, sort_keys=True) + "\n")
        os.chmod(temporary, 0o600)
        os.replace(temporary, mapping_path)
        try:
            append_blocks(api_token, page_id, blocks)
        except BaseException:
            try:
                request(api_token, "PATCH", f"pages/{page_id}", {"in_trash": True})
            except BaseException:
                pass
            mapping.pop(key, None)
            mapping_path.write_text(json.dumps(mapping, indent=2, sort_keys=True) + "\n")
            raise
        page = request(api_token, "GET", f"pages/{page_id}")
        print(f"notion: {page.get('url')}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
