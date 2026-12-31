package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"encoding/asn1"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"net"
	"net/http"
	"sync"
	"time"

	"github.com/coder/websocket"
)

const handshakeTimeout = 15 * time.Second

type relay struct {
	target, host, origin, key, pin string

	pages  fs.FS
	onCert func(sum string)
	onQuit func()
	// 페이지가 저장 결과를 기다리는 시간
	saveWait time.Duration

	mu     sync.Mutex
	tokens map[string]time.Time
	seen   time.Time
	live   int
	// 확인을 기다리는 지문
	offered string
}

func secret() string {
	b := make([]byte, 32)
	rand.Read(b)
	return hex.EncodeToString(b)
}

func newRelay(target, host, pin string, pages fs.FS) *relay {
	return &relay{
		target: target, host: host, origin: "http://" + host,
		key: secret(), pin: pin, pages: pages, tokens: map[string]time.Time{}, seen: time.Now(),
		onCert: func(string) {}, onQuit: func() {}, saveWait: 10 * time.Second,
	}
}

func (r *relay) touch(connections int) {
	r.mu.Lock()
	r.seen, r.live = time.Now(), r.live+connections
	r.mu.Unlock()
}

func (r *relay) idleFor(d time.Duration) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.live == 0 && time.Since(r.seen) >= d
}

func loopback(host string) bool {
	name, _, err := net.SplitHostPort(host)
	return err == nil && (name == "127.0.0.1" || name == "localhost")
}

// 이 중계가 준 페이지에서 온 요청인지 본다. 같은 기기의 다른 포트에 뜬 페이지는 Origin 이 다르다.
func sameOrigin(q *http.Request) bool {
	return q.Header.Get("Origin") == "http://"+q.Host
}

func (r *relay) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("POST /token", r.issueToken)
	mux.HandleFunc("POST /trust", r.trustCert)
	mux.HandleFunc("GET /rdp", r.serveRDP)
	r.handleLogin(mux)
	// 열려 있는 페이지가 가끔 불러 중계가 스스로 끝나지 않게 한다.
	// 열쇠를 함께 보내면 그 열쇠의 중계가 맞는지도 답한다.
	mux.HandleFunc("GET /alive", func(w http.ResponseWriter, q *http.Request) {
		if q.Header.Get("X-Relay-Key") != "" && !r.hasKey(q) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
	mux.HandleFunc("POST /quit", func(w http.ResponseWriter, q *http.Request) {
		if !r.authorized(q) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		w.WriteHeader(http.StatusNoContent)
		go r.onQuit()
	})
	mux.Handle("GET /", http.FileServerFS(r.pages))
	return http.HandlerFunc(func(w http.ResponseWriter, q *http.Request) {
		// 다른 이름으로 127.0.0.1 을 가리키는 페이지(DNS rebinding)를 막는다. 다른 기기의 Tern 은
		// 자기 쪽 포트로 이어 주므로 포트는 다를 수 있다.
		if !loopback(q.Host) {
			log.Printf("다른 주소로 온 요청을 거부했다: Host=%.100q Origin=%.100q", q.Host, q.Header.Get("Origin"))
			w.Header().Set("X-Content-Type-Options", "nosniff")
			http.Error(w, fmt.Sprintf("이 중계는 127.0.0.1 로만 열 수 있습니다. 받은 주소: %.100q", q.Host), http.StatusForbidden)
			return
		}
		r.touch(0)
		h := w.Header()
		h.Set("Content-Security-Policy", "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; "+
			"style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; "+
			"connect-src 'self' data: ws://"+q.Host+"; frame-ancestors 'none'")
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("Cache-Control", "no-store")
		mux.ServeHTTP(w, q)
	})
}

func (r *relay) authorized(q *http.Request) bool {
	return sameOrigin(q) && r.hasKey(q)
}

func (r *relay) hasKey(q *http.Request) bool {
	return subtle.ConstantTimeCompare([]byte(q.Header.Get("X-Relay-Key")), []byte(r.key)) == 1
}

// 페이지 열쇠를 접속 한 번에만 쓰는 토큰으로 바꾼다.
func (r *relay) issueToken(w http.ResponseWriter, q *http.Request) {
	if !r.authorized(q) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	t := secret()
	r.mu.Lock()
	r.tokens[t] = time.Now().Add(time.Minute)
	offered := r.offered
	r.mu.Unlock()
	json.NewEncoder(w).Encode(map[string]string{"token": t, "target": r.target, "cert": offered})
}

func (r *relay) takeToken(t string) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	until, ok := r.tokens[t]
	delete(r.tokens, t)
	return ok && time.Now().Before(until)
}

func (r *relay) serveRDP(w http.ResponseWriter, q *http.Request) {
	if !sameOrigin(q) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	ws, err := websocket.Accept(w, q, nil)
	if err != nil {
		return
	}
	defer ws.CloseNow()
	ws.SetReadLimit(32 << 20)

	first, cancelFirst := context.WithTimeout(q.Context(), handshakeTimeout)
	_, msg, err := ws.Read(first)
	cancelFirst()
	if err != nil {
		return
	}
	req, err := parseRequest(msg)
	if err != nil || !r.takeToken(req.ProxyAuth) || req.Destination != r.target {
		log.Print("접속 요청을 거부했다")
		ws.Close(websocket.StatusPolicyViolation, "rejected")
		return
	}
	server, reply, code, err := r.dial(req.X224)
	if err != nil {
		log.Printf("RDP 서버에 연결하지 못했다: %v", err)
		ws.Write(q.Context(), websocket.MessageBinary, encodeError(code))
		ws.Close(websocket.StatusNormalClosure, "")
		return
	}
	defer server.Close()
	if err := ws.Write(q.Context(), websocket.MessageBinary, reply); err != nil {
		return
	}
	log.Print("연결했다")
	r.touch(1)
	defer r.touch(-1)
	client := websocket.NetConn(q.Context(), ws, websocket.MessageBinary)
	done := make(chan struct{}, 2)
	pump := func(dst io.Writer, src io.Reader) {
		io.CopyBuffer(struct{ io.Writer }{dst}, struct{ io.Reader }{src}, make([]byte, 64<<10))
		done <- struct{}{}
	}
	go pump(server, client)
	go pump(client, server)
	<-done
	log.Print("연결이 끝났다")
}

// 확인받은 지문과 같은지 본다. 아직 없으면 페이지가 보여 줄 수 있게 적어 두고 막는다.
func (r *relay) checkCert(print string) (int, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	switch r.pin {
	case print:
		return 0, nil
	case "":
		r.offered = print
		return codeCertUnknown, errors.New("처음 보는 서버 인증서다")
	}
	return codeCertChanged, errors.New("서버 인증서가 저장한 것과 다르다")
}

// 사용자가 확인한 지문을 받아들인다. 서버가 실제로 보낸 것만 되고, 이미 정한 지문은 바꾸지 못한다.
func (r *relay) trustCert(w http.ResponseWriter, q *http.Request) {
	if !r.authorized(q) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	b, _ := io.ReadAll(io.LimitReader(q.Body, 65))
	r.mu.Lock()
	ok := r.pin == "" && r.offered != "" && r.offered == string(b)
	if ok {
		r.pin = r.offered
	}
	r.mu.Unlock()
	if !ok {
		http.Error(w, "conflict", http.StatusConflict)
		return
	}
	r.onCert(string(b))
	w.WriteHeader(http.StatusNoContent)
}

func (r *relay) dial(x224 []byte) (net.Conn, []byte, int, error) {
	raw, err := net.DialTimeout("tcp", r.target, handshakeTimeout)
	if err != nil {
		return nil, nil, codeUnreachable, err
	}
	fail := func(code int, err error) (net.Conn, []byte, int, error) {
		raw.Close()
		return nil, nil, code, err
	}
	raw.SetDeadline(time.Now().Add(handshakeTimeout))
	if _, err := raw.Write(x224); err != nil {
		return fail(codeUnreachable, err)
	}
	confirm, err := readTPKT(raw)
	if err != nil {
		return fail(codeNegotiation, err)
	}
	// 협상 응답(type 2)이 TLS 계열을 고르지 않으면 암호화되지 않은 연결이 된다.
	if len(confirm) < 19 || confirm[11] != 2 || confirm[15] == 0 {
		return fail(codeNegotiation, errors.New("서버가 TLS 를 쓰는 보안 방식을 받지 않았다"))
	}
	host, _, _ := net.SplitHostPort(r.target)
	// RDP 서버는 보통 자체 서명 인증서를 쓴다. CA 대신 지문(pin)으로 확인한다.
	conn := tls.Client(raw, &tls.Config{
		ServerName: host, InsecureSkipVerify: true, MinVersion: tls.VersionTLS12,
		// Go 는 캐시가 있어야 TLS 1.3 의 psk_key_exchange_modes 를 보낸다. 그것이 없으면 Windows 11 의
		// RDP 가 핸드셰이크 직후 internal error 로 끊는다. 매번 새로 만들어 세션은 이어 쓰지 않는다.
		ClientSessionCache: tls.NewLRUClientSessionCache(1),
	})
	if err := conn.Handshake(); err != nil {
		return fail(codeTLS, err)
	}
	var chain [][]byte
	for _, c := range conn.ConnectionState().PeerCertificates {
		chain = append(chain, c.Raw)
	}
	if len(chain) == 0 {
		return fail(codeTLS, errors.New("서버 인증서가 없다"))
	}
	sum := sha256.Sum256(chain[0])
	print := hex.EncodeToString(sum[:])
	log.Printf("서버 인증서 SHA-256 %s", print)
	if code, err := r.checkCert(print); err != nil {
		return fail(code, err)
	}
	reply, err := asn1.Marshal(cleanPathPDU{
		Version: cleanPathVersion, X224: confirm, CertChain: chain, ServerAddr: raw.RemoteAddr().String(),
	})
	if err != nil {
		return fail(codeGeneral, err)
	}
	raw.SetDeadline(time.Time{})
	return conn, reply, 0, nil
}

func readTPKT(r io.Reader) ([]byte, error) {
	head := make([]byte, 4)
	if _, err := io.ReadFull(r, head); err != nil {
		return nil, err
	}
	n := int(head[2])<<8 | int(head[3])
	if head[0] != 3 || n < 7 || n > 4096 {
		return nil, errors.New("RDP 응답이 아니다")
	}
	b := make([]byte, n)
	copy(b, head)
	_, err := io.ReadFull(r, b[4:])
	return b, err
}
