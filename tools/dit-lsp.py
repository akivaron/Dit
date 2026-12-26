#!/usr/bin/env python3
"""Minimal zero-dependency stdio LSP server for Dit (.dt) files."""

import json
import os
import re
import subprocess
import sys
from urllib.parse import unquote, urlparse

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIT_BIN = os.environ.get("DIT", os.path.join(REPO_ROOT, "build", "dit"))
REF_RE = re.compile(r"\b[fc](\d+)\b")
CALL_RE = re.compile(r"\bc(\d+)\b")
FN_DEF_RE = re.compile(r"^(\s*)(f(\d+))(?:\s+(\S+))?")


def read_message():
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line in (b"\r\n", b"\n"):
            break
        if b":" in line:
            key, val = line.decode("ascii", errors="replace").split(":", 1)
            headers[key.strip().lower()] = val.strip()
    length = int(headers.get("content-length", "0"))
    if length <= 0:
        return None
    body = sys.stdin.buffer.read(length)
    if len(body) < length:
        return None
    return json.loads(body.decode("utf-8"))


def send_message(msg):
    body = json.dumps(msg, separators=(",", ":")).encode("utf-8")
    header = f"Content-Length: {len(body)}\r\n\r\n".encode("ascii")
    sys.stdout.buffer.write(header + body)
    sys.stdout.buffer.flush()


def send_response(req_id, result):
    send_message({"jsonrpc": "2.0", "id": req_id, "result": result})


def send_notification(method, params):
    send_message({"jsonrpc": "2.0", "method": method, "params": params})


def uri_to_path(uri):
    parsed = urlparse(uri)
    if parsed.scheme != "file":
        return None
    return unquote(parsed.path)


def check_document(uri, text):
    diagnostics = []
    try:
        proc = subprocess.run(
            [DIT_BIN, "check", "--json"],
            input=text,
            text=True,
            capture_output=True,
            timeout=5,
        )
        raw = proc.stdout.strip()
        if raw:
            data = json.loads(raw)
            if not data.get("ok", False):
                err_msg = data.get("error", "check failed")
                fn_id = data.get("fn")
                if fn_id is not None:
                    err_msg = f"{err_msg} (f{fn_id})"
                line = max(0, int(data.get("line", 1)) - 1)
                diagnostics.append(
                    {
                        "range": {
                            "start": {"line": line, "character": 0},
                            "end": {"line": line, "character": 1},
                        },
                        "severity": 1,
                        "source": "dit",
                        "message": err_msg,
                    }
                )
    except (OSError, subprocess.SubprocessError, ValueError, json.JSONDecodeError):
        pass
    send_notification(
        "textDocument/publishDiagnostics",
        {"uri": uri, "diagnostics": diagnostics},
    )


def get_doc_text(uri, docs):
    text = docs.get(uri)
    if text is not None:
        return text
    path = uri_to_path(uri)
    if path and os.path.isfile(path):
        try:
            with open(path, "r", encoding="utf-8") as f:
                return f.read()
        except OSError:
            return None
    return None


def get_hover(uri, position, docs):
    path = uri_to_path(uri)
    text = get_doc_text(uri, docs)
    if not text:
        return None

    lines = text.splitlines()
    line_idx = position.get("line", 0)
    char_idx = position.get("character", 0)
    if line_idx < 0 or line_idx >= len(lines):
        return None

    line_text = lines[line_idx]
    fn_id = None
    for match in REF_RE.finditer(line_text):
        if match.start() <= char_idx <= match.end():
            fn_id = match.group(1)
            break
    if fn_id is None:
        return None

    try:
        if path and os.path.isfile(path):
            proc = subprocess.run(
                [DIT_BIN, "show", fn_id, path],
                text=True,
                capture_output=True,
                timeout=5,
            )
        else:
            proc = subprocess.run(
                [DIT_BIN, "show", fn_id],
                input=text,
                text=True,
                capture_output=True,
                timeout=5,
            )
    except (OSError, subprocess.SubprocessError):
        return None

    out = proc.stdout.strip()
    if proc.returncode != 0 or not out:
        return None
    return {"contents": {"kind": "markdown", "value": f"```dit\n{out}\n```"}}


def get_definition(uri, position, docs):
    text = get_doc_text(uri, docs)
    if not text:
        return None

    lines = text.splitlines()
    line_idx = position.get("line", 0)
    char_idx = position.get("character", 0)
    if line_idx < 0 or line_idx >= len(lines):
        return None

    line_text = lines[line_idx]
    target_id = None
    for match in CALL_RE.finditer(line_text):
        if match.start() <= char_idx <= match.end():
            target_id = match.group(1)
            break
    if target_id is None:
        return None

    for idx, line in enumerate(lines):
        match = FN_DEF_RE.match(line)
        if match and match.group(3) == target_id:
            return {
                "uri": uri,
                "range": {
                    "start": {"line": idx, "character": match.start(2)},
                    "end": {"line": idx, "character": match.end(2)},
                },
            }
    return None


def get_document_symbols(uri, docs):
    text = get_doc_text(uri, docs)
    if not text:
        return []

    symbols = []
    for idx, line in enumerate(text.splitlines()):
        match = FN_DEF_RE.match(line)
        if not match:
            continue
        start_col = match.start(2)
        end_col = match.end(2)
        symbols.append(
            {
                "name": match.group(2),
                "detail": match.group(4) or "",
                "kind": 12,
                "range": {
                    "start": {"line": idx, "character": start_col},
                    "end": {"line": idx, "character": len(line)},
                },
                "selectionRange": {
                    "start": {"line": idx, "character": start_col},
                    "end": {"line": idx, "character": end_col},
                },
            }
        )
    return symbols


def main():
    if len(sys.argv) > 1 and sys.argv[1] in ("--help", "-h"):
        print("usage: dit-lsp.py [--help] (stdio LSP server for .dt files)")
        return 0

    docs = {}
    shutdown_requested = False

    while True:
        msg = read_message()
        if msg is None:
            break
        method = msg.get("method")
        req_id = msg.get("id")
        params = msg.get("params") or {}

        if method == "initialize":
            send_response(
                req_id,
                {
                    "capabilities": {
                        "textDocumentSync": 1,
                        "hoverProvider": True,
                        "definitionProvider": True,
                        "documentSymbolProvider": True,
                    },
                    "serverInfo": {"name": "dit-lsp", "version": "0.1.0"},
                },
            )
        elif method == "initialized":
            continue
        elif method == "textDocument/didOpen":
            td = params.get("textDocument") or {}
            uri = td.get("uri")
            if uri is not None:
                text = td.get("text", "")
                docs[uri] = text
                check_document(uri, text)
        elif method == "textDocument/didChange":
            td = params.get("textDocument") or {}
            uri = td.get("uri")
            changes = params.get("contentChanges") or []
            if uri is not None and changes:
                text = changes[-1].get("text", "")
                docs[uri] = text
                check_document(uri, text)
        elif method == "textDocument/didSave":
            td = params.get("textDocument") or {}
            uri = td.get("uri")
            if uri is not None:
                text = params.get("text")
                if text is None:
                    text = docs.get(uri)
                if text is None:
                    path = uri_to_path(uri)
                    if path and os.path.isfile(path):
                        with open(path, "r", encoding="utf-8") as f:
                            text = f.read()
                if text is not None:
                    docs[uri] = text
                    check_document(uri, text)
        elif method == "textDocument/hover":
            td = params.get("textDocument") or {}
            uri = td.get("uri")
            pos = params.get("position") or {}
            result = get_hover(uri, pos, docs) if uri is not None else None
            send_response(req_id, result)
        elif method == "textDocument/definition":
            td = params.get("textDocument") or {}
            uri = td.get("uri")
            pos = params.get("position") or {}
            result = get_definition(uri, pos, docs) if uri is not None else None
            send_response(req_id, result)
        elif method == "textDocument/documentSymbol":
            td = params.get("textDocument") or {}
            uri = td.get("uri")
            result = get_document_symbols(uri, docs) if uri is not None else []
            send_response(req_id, result)
        elif method == "shutdown":
            shutdown_requested = True
            send_response(req_id, None)
        elif method == "exit":
            return 0 if shutdown_requested else 1
        elif req_id is not None:
            send_response(req_id, None)

    return 0


if __name__ == "__main__":
    sys.exit(main())
