"""Compare direct clangd hover after rapid open/close and open/change/close.

Run from the checkout with Python 3.9+ and clangd on PATH. A single worker
makes a stalled preamble easier to observe. These flags are probe-only.
"""

import json
from pathlib import Path
import queue
import subprocess
import tempfile
import threading
import time


SOURCE = "int variable;\nint main() { return variable; }\n"


def read_replies(stream, replies):
    # Drain notifications too. With empty client capabilities clangd needs no
    # client-side handlers. Keep stderr on disk so it cannot fill a pipe.
    try:
        while line := stream.readline():
            if line.lower().startswith(b"content-length:"):
                size = int(line.split(b":")[1])
                while stream.readline().strip():
                    pass
                message = json.loads(stream.read(size))
                if "id" in message:
                    replies.put(message)
    finally:
        replies.put(None)


def probe(root, paths, edit):
    command = ["clangd", "-j=1", "--background-index=0", "--enable-config=0", "--log=info"]
    with tempfile.TemporaryFile() as log, subprocess.Popen(
        command, cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log
    ) as server:
        replies = queue.Queue()
        reader = threading.Thread(target=read_replies, args=(server.stdout, replies))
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
            reply = replies.get(timeout=10)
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
                server.kill()
                server.wait()
                log.seek(0)
                received = b"<-- textDocument/hover(2)" in log.read()
                print(f"{label}: hover timed out after 10 s, server logged receipt={received}")
                return False
            if not result or "variable" not in str(result["contents"]):
                raise RuntimeError(f"{label}: unexpected hover {result}")
            print(f"{label}: hover {(time.monotonic() - start) * 1000:.1f} ms")
            request("shutdown", None, 3)
            send("exit", None)
            server.wait(timeout=5)
            return server.returncode == 0
        finally:
            if server.poll() is None:
                server.kill()
            reader.join()


def main():
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        paths = [root / f"unit{i}.cpp" for i in range(21)]
        for path in paths:
            path.write_text(SOURCE, encoding="utf-8")
        results = [probe(root, paths, edit) for edit in (False, True)]
        return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
