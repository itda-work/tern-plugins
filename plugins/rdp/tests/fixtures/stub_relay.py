"""가짜 중계. 띄운 Tern 이 끝나면 함께 끝난다."""
import json, os, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = "abc123"
parent = os.getppid()


class Handler(BaseHTTPRequestHandler):
    def answer(self, code):
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        self.answer(204 if self.path != "/alive" or self.headers["X-Relay-Key"] == KEY else 403)

    def do_POST(self):
        ok = self.path == "/quit" and self.headers["X-Relay-Key"] == KEY and self.headers["Origin"] == origin
        self.answer(204 if ok else 403)
        if ok:
            os._exit(0)

    def log_message(self, *_):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
origin = f"http://127.0.0.1:{server.server_port}"
threading.Thread(target=server.serve_forever, daemon=True).start()
# 시험이 터미널에서 기다리기 시작한 뒤에 블록이 열리게 한다.
time.sleep(1.5)
state = {"url": f"{origin}/#{KEY}", "cert": ""}
with open(sys.argv[sys.argv.index("--state") + 1], "w") as f:
    json.dump(state, f)
print(json.dumps(state), flush=True)
while os.getppid() == parent:
    time.sleep(0.2)
