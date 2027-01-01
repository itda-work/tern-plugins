"""가짜 중계. 띄운 Tern 이 끝나면 함께 끝난다."""
import json, os, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = "abc123"
parent = os.getppid()
served = set()


class Handler(BaseHTTPRequestHandler):
    def answer(self, code):
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        self.answer(204 if self.path != "/alive" or self.headers["X-Relay-Key"] == KEY else 403)

    def do_POST(self):
        path, _, query = self.path.partition("?")
        body = self.rfile.read(int(self.headers["Content-Length"] or 0)).decode()
        if self.headers["X-Relay-Key"] != KEY or self.headers["Origin"] != origin:
            return self.answer(403)
        if path == "/save/wait":
            # 페이지에서 로그인에 성공해 한 번 저장해 달라고 한 것처럼 답한다.
            if query in served:
                time.sleep(3600)
            served.add(query)
            wanted = json.dumps({"save": True, "user": "tester", "password": "비밀 pw"}).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(wanted)))
            self.end_headers()
            self.wfile.write(wanted)
            return
        if path in ("/login", "/save/done"):
            with open(LOG, "a") as f:
                f.write(f"{path} {query.startswith('ticket=')} {body}\n")
        self.answer(204)
        if path == "/quit":
            os._exit(0)

    def log_message(self, *_):
        pass


STATE = sys.argv[sys.argv.index("--state") + 1]
LOG = STATE + ".log"
server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
origin = f"http://127.0.0.1:{server.server_port}"
threading.Thread(target=server.serve_forever, daemon=True).start()
# 시험이 터미널에서 기다리기 시작한 뒤에 블록이 열리게 한다. slow-pc 는 그사이 다시 불러올 틈을 준다.
time.sleep(4 if "slow-pc" in " ".join(sys.argv) else 1.5)
state = {"url": f"{origin}/#{KEY}", "cert": ""}
with open(STATE, "w") as f:
    json.dump(state, f)
print(json.dumps(state), flush=True)
while os.getppid() == parent:
    time.sleep(0.2)
