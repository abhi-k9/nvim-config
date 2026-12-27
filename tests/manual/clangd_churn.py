"""Compare direct clangd hover after rapid open/close and open/change/close.

Run from the checkout with Python 3.9+ and clangd on PATH. A single worker
makes a stalled preamble easier to observe. These flags are probe-only.
"""

import argparse
import json
import os
from pathlib import Path
import queue
import subprocess
import tempfile
import threading
import time
from urllib.parse import unquote


SOURCE = "int variable;\nint main() { return variable; }\n"


def same_uri(left, right):
    # clangd can escape the drive colon differently from Path.as_uri().
    return os.path.normcase(unquote(left)) == os.path.normcase(unquote(right))


def read_replies(stream, replies, diagnostic_uri):
    # Drain notifications too. With empty client capabilities clangd needs no
    # client-side handlers. Keep stderr on disk so it cannot fill a pipe.
    try:
        while line := stream.readline():
            if line.lower().startswith(b"content-length:"):
                size = int(line.split(b":")[1])
                while stream.readline().strip():
                    pass
                message = json.loads(stream.read(size))
                if "id" in message or (
                    message.get("method") == "textDocument/publishDiagnostics"
                    and same_uri(message["params"]["uri"], diagnostic_uri)
                ):
                    replies.put(message)
    finally:
        replies.put(None)


def matches(name, result, uri):
    # Check positions as well as names. All fixture positions are ASCII.
    if name == "definition":
        return any(same_uri(loc["uri"], uri) and loc["range"]["start"] == dict(line=0, character=4)
                   for loc in result)
    if name == "references":
        lines = {loc["range"]["start"]["line"] for loc in result if same_uri(loc["uri"], uri)}
        return {0, 1, 2} <= lines
    if name == "completion":
        return any(item.get("filterText") == "variable" for item in result["items"])
    if name == "documentSymbol":
        return {"variable", "main", "copy"} <= {symbol["name"] for symbol in result}
    if name == "inlayHint":
        return any(hint["position"]["line"] == 2 and "int" in str(hint["label"]) for hint in result)
    if name == "semanticTokens/full":
        # The first relative token starts at 'variable' in 'int variable;'.
        return result["data"][:3] == [0, 4, 8] and len(result["data"]) % 5 == 0
    if name == "diagnostics":
        return any("missing_name" in d["message"] and d["range"]["start"]["line"] == 3
                   for d in result)
    return name == "hover" and "variable" in str(result["contents"])


def follow_up(send, replies, uri, timed_out):
    # Use a separate document so the new work cannot invalidate the original
    # hover. Its deliberate error distinguishes diagnostics from close clears.
    doc = dict(uri=uri)
    if timed_out:
        send("$/cancelRequest", dict(id=2))
    send("textDocument/didOpen", dict(textDocument=dict(
        doc, languageId="cpp", version=1,
        text=SOURCE + "auto copy = variable;\nint broken = missing_name;\n",
    )))
    position = dict(line=1, character=21)
    extent = dict(start=dict(line=0, character=0), end=dict(line=4, character=0))
    requests = {
        "definition": dict(position=position),
        "completion": dict(position=position),
        "references": dict(position=position, context=dict(includeDeclaration=True)),
        "documentSymbol": {},
        "inlayHint": dict(range=extent),
        "semanticTokens/full": {},
        "hover": dict(position=position),
    }
    # Do not serialize behind another stalled request. Match by ID, including
    # late replies to the original hover, under one shared observation window.
    pending = {i: name for i, name in enumerate(requests, 3)}
    for i, name in pending.items():
        send("textDocument/" + name, dict(textDocument=doc, **requests[name]), i)
    pending[None] = "diagnostics"
    if timed_out:
        pending[2] = "original hover"
    deadline = time.monotonic() + 10
    while pending:
        try:
            reply = replies.get(timeout=max(0, deadline - time.monotonic()))
        except queue.Empty:
            break
        if reply is None:
            raise RuntimeError("clangd closed stdout during follow-up")
        if "id" not in reply and None not in pending:
            continue  # Diagnostics can be republished.
        name = pending.pop(reply.get("id"))
        result = reply.get("result")
        if name == "original hover":
            if "error" in reply:
                print("original hover after cancellation:", reply["error"]["code"])
                continue
            name = "hover"  # Cancellation can race a successful response.
            print("original hover replied after cancellation")
        if "error" in reply:
            raise RuntimeError(f"{name}: {reply['error']}")
        if name == "diagnostics":
            result = reply["params"]["diagnostics"]
        if not result or not matches(name, result, uri):
            raise RuntimeError(f"{name}: unexpected content")
        print(f"  {name}: verified")
    if pending:
        print("no reply within follow-up window:", ", ".join(pending.values()))
    return not pending


def probe(root, paths, edit, follow):
    command = ["clangd", "-j=1", "--background-index=0", "--enable-config=0", "--log=info"]
    with tempfile.TemporaryFile() as log, subprocess.Popen(
        command, cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log
    ) as server:
        replies = queue.Queue()
        uri = (root / "follow.cpp").as_uri()
        reader = threading.Thread(target=read_replies, args=(server.stdout, replies, uri))
        reader.start()

        def send(method, params, request_id=None):
            message = dict(jsonrpc="2.0", method=method, params=params)
            if request_id is not None:
                message["id"] = request_id
            body = json.dumps(message).encode()
            server.stdin.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
            server.stdin.flush()

        def request(method, params, request_id):
            send(method, params, request_id)
            deadline = time.monotonic() + 10
            while True:
                reply = replies.get(timeout=max(0, deadline - time.monotonic()))
                if reply is None or "id" in reply:
                    break  # Ignore repeated diagnostics during shutdown.
            if not reply or reply["id"] != request_id or "result" not in reply:
                raise RuntimeError(f"{method}: unexpected response {reply}")
            return reply["result"]

        label = "open/change/close" if edit else "open/close"
        try:
            request("initialize", dict(processId=None, rootUri=root.as_uri(), capabilities={}), 1)
            send("initialized", {})
            for path in paths:
                doc = dict(uri=path.as_uri())
                send("textDocument/didOpen", dict(
                    textDocument=dict(doc, languageId="cpp", version=1, text=SOURCE),
                ))
                if path == paths[-1]:
                    break  # Keep the same fresh hover target in both runs.
                if edit:
                    send("textDocument/didChange", dict(
                        textDocument=dict(doc, version=2),
                        contentChanges=[dict(text=SOURCE + "// edit\n")],
                    ))
                send("textDocument/didClose", dict(textDocument=doc))

            start = time.monotonic()
            try:
                result = request("textDocument/hover", dict(
                    textDocument=doc, position=dict(line=1, character=21),
                ), 2)
            except queue.Empty:
                if follow:
                    print(f"{label}: hover timed out after 10 s, probing other requests", flush=True)
                    follow_up(send, replies, uri, True)
                server.kill()
                server.wait()
                log.seek(0)
                trace = log.read()
                received = b"<-- textDocument/hover(2)" in trace
                print(f"{label}: hover timed out after 10 s, server logged receipt={received}")
                if follow:
                    # Print only method names and IDs, never the server's paths.
                    for line in trace.splitlines():
                        if b"<-- " in line:
                            method = line.split(b"<-- ", 1)[1]
                            if method == b"$/cancelRequest" or method.endswith(b")"):
                                print("  received:", method.decode(errors="replace"))
                return False
            if not result or "variable" not in str(result["contents"]):
                raise RuntimeError(f"{label}: unexpected hover {result}")
            print(f"{label}: hover {(time.monotonic() - start) * 1000:.1f} ms")
            if follow and not follow_up(send, replies, uri, False):
                return False
            request("shutdown", None, 10)
            send("exit", None)
            server.wait(timeout=5)
            return server.returncode == 0
        finally:
            if server.poll() is None:
                server.kill()
            reader.join()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--follow-up", action="store_true",
                        help="probe other requests on a new document after each hover")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        paths = [root / f"unit{i}.cpp" for i in range(21)]
        for path in paths:
            path.write_text(SOURCE, encoding="utf-8")
        results = [probe(root, paths, edit, args.follow_up) for edit in (False, True)]
        return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
