package main

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/asn1"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

var x224Request = []byte{3, 0, 0, 19, 14, 0xe0, 0, 0, 0, 0, 0, 1, 0, 8, 0, 3, 0, 0, 0}

// 협상과 TLS 뒤에 받은 바이트를 그대로 돌려주는 가짜 RDP 서버.
func fakeServer(t *testing.T, protocol byte) (string, string) {
	t.Helper()
	key, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	tpl := &x509.Certificate{SerialNumber: big.NewInt(1), NotAfter: time.Now().Add(time.Hour)}
	der, err := x509.CreateCertificate(rand.Reader, tpl, tpl, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func() {
				defer c.Close()
				if _, err := readTPKT(c); err != nil {
					return
				}
				c.Write([]byte{3, 0, 0, 19, 14, 0xd0, 0, 0, 0, 0, 0, 2, 0, 8, 0, protocol, 0, 0, 0})
				s := tls.Server(c, &tls.Config{
					Certificates: []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: key}},
					// Windows 11 처럼 psk_key_exchange_modes(45) 가 없는 클라이언트를 받지 않는다.
					GetConfigForClient: func(h *tls.ClientHelloInfo) (*tls.Config, error) {
						if !slices.Contains(h.Extensions, 45) {
							return nil, errors.New("psk_key_exchange_modes 가 없다")
						}
						return nil, nil
					},
				})
				io.Copy(s, s)
			}()
		}
	}()
	sum := sha256.Sum256(der)
	return ln.Addr().String(), hex.EncodeToString(sum[:])
}

func start(t *testing.T, target, pin string) *relay {
	t.Helper()
	s := httptest.NewUnstartedServer(nil)
	r := newRelay(target, s.Listener.Addr().String(), pin, os.DirFS("web"))
	s.Config.Handler = r.handler()
	s.Start()
	t.Cleanup(s.Close)
	return r
}

func token(t *testing.T, r *relay, origin, key string) (string, int) {
	t.Helper()
	q, _ := http.NewRequest("POST", r.origin+"/token", nil)
	q.Header.Set("Origin", origin)
	q.Header.Set("X-Relay-Key", key)
	res, err := http.DefaultClient.Do(q)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	var v struct{ Token string }
	json.NewDecoder(res.Body).Decode(&v)
	return v.Token, res.StatusCode
}

func open(t *testing.T, r *relay, tok, dest string) (*websocket.Conn, *cleanPathPDU, error) {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	ws, _, err := websocket.Dial(ctx, "ws://"+r.host+"/rdp", &websocket.DialOptions{HTTPHeader: http.Header{"Origin": {r.origin}}})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ws.CloseNow() })
	b, err := asn1.Marshal(cleanPathPDU{Version: cleanPathVersion, Destination: dest, ProxyAuth: tok, X224: x224Request})
	if err != nil {
		t.Fatal(err)
	}
	ws.Write(ctx, websocket.MessageBinary, b)
	_, msg, err := ws.Read(ctx)
	if err != nil {
		return ws, nil, err
	}
	var p cleanPathPDU
	if _, err := asn1.Unmarshal(msg, &p); err != nil {
		t.Fatal(err)
	}
	return ws, &p, nil
}

func TestRelaysAfterTLS(t *testing.T) {
	target, pin := fakeServer(t, 2)
	r := start(t, target, pin)
	tok, _ := token(t, r, r.origin, r.key)
	ws, p, err := open(t, r, tok, target)
	if err != nil {
		t.Fatal(err)
	}
	if p.Error.Code != 0 || len(p.CertChain) != 1 || len(p.X224) != 19 {
		t.Fatalf("응답이 다르다: %+v", p)
	}
	want := bytes.Repeat([]byte("화면"), 50000)
	c := websocket.NetConn(t.Context(), ws, websocket.MessageBinary)
	go c.Write(want)
	got := make([]byte, len(want))
	if _, err := io.ReadFull(c, got); err != nil || !bytes.Equal(got, want) {
		t.Fatalf("바이트가 그대로 돌아오지 않았다: %v", err)
	}
	if _, _, err := open(t, r, tok, target); err == nil {
		t.Fatal("쓴 토큰을 다시 받았다")
	}
}

func TestRejects(t *testing.T) {
	target, _ := fakeServer(t, 2)
	r := start(t, target, "")
	if _, _, err := open(t, r, "", target); err == nil {
		t.Fatal("토큰 없이 연결했다")
	}
	tok, _ := token(t, r, r.origin, r.key)
	if _, _, err := open(t, r, tok, "10.0.0.1:3389"); err == nil {
		t.Fatal("다른 대상으로 연결했다")
	}
	if _, code := token(t, r, "http://evil.example", r.key); code != http.StatusForbidden {
		t.Fatalf("다른 Origin 에 토큰을 냈다: %d", code)
	}
	if _, code := token(t, r, r.origin, "wrong"); code != http.StatusForbidden {
		t.Fatalf("틀린 열쇠에 토큰을 냈다: %d", code)
	}
	_, res, err := websocket.Dial(t.Context(), "ws://"+r.host+"/rdp", &websocket.DialOptions{HTTPHeader: http.Header{"Origin": {"http://evil.example"}}})
	if err == nil || res.StatusCode != http.StatusForbidden {
		t.Fatal("다른 Origin 의 WebSocket 을 받았다")
	}
	q, _ := http.NewRequest("GET", r.origin+"/", nil)
	q.Host = "evil.example"
	if res, err := http.DefaultClient.Do(q); err != nil || res.StatusCode != http.StatusForbidden {
		t.Fatal("다른 Host 를 받았다")
	}
}

// 다른 기기의 Tern 은 이 중계를 자기 쪽 127.0.0.1 의 다른 포트로 이어 준다.
func TestForwardedPort(t *testing.T) {
	r := start(t, "127.0.0.1:1", "")
	for _, c := range []struct {
		host, origin string
		code         int
	}{
		{"127.0.0.1:59824", "http://127.0.0.1:59824", http.StatusOK},
		{"localhost:59824", "http://localhost:59824", http.StatusOK},
		{"127.0.0.1:59824", "http://127.0.0.1:8000", http.StatusForbidden},
		{"127.0.0.1:59824", "", http.StatusForbidden},
		{"evil.example:59824", "http://evil.example:59824", http.StatusForbidden},
		{"127.0.0.1.evil.example:80", "http://127.0.0.1.evil.example:80", http.StatusForbidden},
	} {
		q, _ := http.NewRequest("POST", r.origin+"/token", nil)
		q.Host = c.host
		q.Header.Set("Origin", c.origin)
		q.Header.Set("X-Relay-Key", r.key)
		res, err := http.DefaultClient.Do(q)
		if err != nil || res.StatusCode != c.code {
			t.Errorf("%s %s: %v %v", c.host, c.origin, res, err)
		}
	}
}

func TestServerProblems(t *testing.T) {
	good, _ := fakeServer(t, 2)
	plain, _ := fakeServer(t, 0)
	for _, c := range []struct {
		name, target, pin string
		code              int
	}{
		{"바뀐 인증서", good, strings.Repeat("0", 64), codeCertChanged},
		{"암호화 없는 서버", plain, "", codeNegotiation},
		{"닫힌 포트", "127.0.0.1:1", "", codeUnreachable},
	} {
		r := start(t, c.target, c.pin)
		tok, _ := token(t, r, r.origin, r.key)
		_, p, err := open(t, r, tok, c.target)
		if err != nil || p.Error.Code != c.code {
			t.Errorf("%s: %v %+v", c.name, err, p)
		}
	}
}

func TestIdle(t *testing.T) {
	r := newRelay("127.0.0.1:1", "127.0.0.1:2", "", nil)
	r.seen = time.Now().Add(-time.Hour)
	if !r.idleFor(time.Minute) {
		t.Fatal("쓰지 않는데 남는다")
	}
	r.live = 1
	if r.idleFor(time.Minute) {
		t.Fatal("접속 중에 끝난다")
	}
}

func trust(t *testing.T, r *relay, origin, key, sum string) int {
	t.Helper()
	q, _ := http.NewRequest("POST", r.origin+"/trust", strings.NewReader(sum))
	q.Header.Set("Origin", origin)
	q.Header.Set("X-Relay-Key", key)
	res, err := http.DefaultClient.Do(q)
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	return res.StatusCode
}

// 처음 보는 인증서는 확인받을 때까지 막고, 확인한 뒤에는 떠 있는 동안 바뀌어도 막는다.
func TestAsksForFirstCert(t *testing.T) {
	first, sum := fakeServer(t, 2)
	other, otherSum := fakeServer(t, 2)
	r := start(t, first, "")
	var told []string
	r.onCert = func(s string) { told = append(told, s) }
	try := func(target string, code int) {
		t.Helper()
		r.target = target
		tok, _ := token(t, r, r.origin, r.key)
		_, p, err := open(t, r, tok, target)
		if err != nil || p.Error.Code != code {
			t.Fatalf("%v, 받은 오류 %d, 기대한 오류 %d", err, p.Error.Code, code)
		}
		if code != 0 && len(p.CertChain) != 0 {
			t.Fatal("막으면서 서버 응답을 넘겼다")
		}
	}
	answer := func(want int, origin, key, sum string) {
		t.Helper()
		if got := trust(t, r, origin, key, sum); got != want {
			t.Fatalf("확인 응답 %d, 기대 %d", got, want)
		}
	}
	answer(http.StatusConflict, r.origin, r.key, "")
	answer(http.StatusConflict, r.origin, r.key, sum)
	try(first, codeCertUnknown)
	try(first, codeCertUnknown)
	answer(http.StatusForbidden, "http://evil.example", r.key, sum)
	answer(http.StatusForbidden, r.origin, "wrong", sum)
	answer(http.StatusConflict, r.origin, r.key, otherSum)
	try(first, codeCertUnknown)
	answer(http.StatusNoContent, r.origin, r.key, sum)
	try(first, 0)
	try(other, codeCertChanged)
	answer(http.StatusConflict, r.origin, r.key, otherSum)
	try(first, 0)
	if !slices.Equal(told, []string{sum}) {
		t.Fatalf("확인한 지문을 한 번만 알려야 한다: %v", told)
	}
}

func TestAliveAndQuit(t *testing.T) {
	r := start(t, "127.0.0.1:1", "")
	quit := make(chan struct{}, 9)
	r.onQuit = func() { quit <- struct{}{} }
	for _, c := range []struct {
		method, path, origin, key string
		code                      int
	}{
		{"GET", "/alive", "", "", http.StatusNoContent},
		{"GET", "/alive", "", r.key, http.StatusNoContent},
		{"GET", "/alive", "", "wrong", http.StatusForbidden},
		{"POST", "/quit", r.origin, "wrong", http.StatusForbidden},
		{"POST", "/quit", "http://evil.example", r.key, http.StatusForbidden},
		{"POST", "/quit", r.origin, r.key, http.StatusNoContent},
	} {
		q, _ := http.NewRequest(c.method, "http://"+r.host+c.path, nil)
		q.Header.Set("Origin", c.origin)
		q.Header.Set("X-Relay-Key", c.key)
		res, err := http.DefaultClient.Do(q)
		if err != nil || res.StatusCode != c.code {
			t.Fatalf("%+v: %v %v", c, err, res)
		}
		res.Body.Close()
	}
	<-quit
	if len(quit) != 0 {
		t.Fatal("거부한 요청으로 끝내려 했다")
	}
}

func TestSaveState(t *testing.T) {
	path := filepath.Join(t.TempDir(), "relay.json")
	for _, cert := range []string{"", "abc"} {
		if err := saveState(path, "http://127.0.0.1:1/#key", cert); err != nil {
			t.Fatal(err)
		}
		b, _ := os.ReadFile(path)
		var v struct{ URL, Cert string }
		if err := json.Unmarshal(b, &v); err != nil || v.URL != "http://127.0.0.1:1/#key" || v.Cert != cert {
			t.Fatalf("%v %s", err, b)
		}
		if info, _ := os.Stat(path); info.Mode().Perm() != 0o600 {
			t.Fatalf("다른 사용자가 읽을 수 있다: %v", info.Mode())
		}
	}
}

func TestLoginHandoff(t *testing.T) {
	s := httptest.NewUnstartedServer(nil)
	r := newRelay("127.0.0.1:1", s.Listener.Addr().String(), "", nil)
	r.saveWait = 300 * time.Millisecond
	s.Config.Handler = r.handler()
	s.Start()
	t.Cleanup(s.Close)
	post := func(path, key, body string) (int, string) {
		q, _ := http.NewRequest("POST", r.origin+path, strings.NewReader(body))
		q.Header.Set("Origin", r.origin)
		q.Header.Set("X-Relay-Key", key)
		res, err := http.DefaultClient.Do(q)
		if err != nil {
			t.Error(err)
			return 0, ""
		}
		defer res.Body.Close()
		b, _ := io.ReadAll(res.Body)
		return res.StatusCode, string(b)
	}
	want := func(code int, text, path, key, body string) {
		t.Helper()
		if c, b := post(path, key, body); c != code || text != "" && b != text {
			t.Fatalf("%s: %d %q", path, c, b)
		}
	}
	const login = `{"user":"u","password":"비밀"}`
	for _, path := range []string{"/login", "/login/take", "/save", "/save/wait", "/save/done"} {
		want(http.StatusForbidden, "", path+"?ticket=a", "wrong", login)
		want(http.StatusForbidden, "", path, r.key, login)
	}
	want(http.StatusBadRequest, "", "/login?ticket=a", r.key, "{")
	want(http.StatusBadRequest, "", "/login?ticket=a", r.key, `"`+strings.Repeat("x", loginMax)+`"`)

	// 맡긴 것은 같은 번호표로 한 번만 가져간다.
	want(http.StatusNoContent, "", "/login?ticket=a", r.key, login)
	want(http.StatusNoContent, "", "/login/take?ticket=b", r.key, "")
	want(http.StatusOK, login, "/login/take?ticket=a", r.key, "")
	want(http.StatusNoContent, "", "/login/take?ticket=a", r.key, "")

	// 기다리는 창이 없거나, 창이 답하지 않거나, 저장에 실패하면 실패라고 답한다.
	want(http.StatusGatewayTimeout, "", "/save?ticket=a", r.key, login)
	for _, c := range []struct {
		done string
		code int
	}{{"", http.StatusGatewayTimeout}, {"false", http.StatusGatewayTimeout}, {"true", http.StatusNoContent}} {
		got := make(chan string)
		go func() {
			_, b := post("/save/wait?ticket=a", r.key, "")
			if c.done != "" {
				post("/save/done?ticket=a", r.key, c.done)
			}
			got <- b
		}()
		want(c.code, "", "/save?ticket=a", r.key, login)
		if b := <-got; b != login {
			t.Fatalf("창이 받은 것이 다르다: %q", b)
		}
	}

	// 답을 못 받은 앞선 요청이 다음 요청의 결과를 가로채지 않는다.
	first := make(chan int)
	go func() { c, _ := post("/save?ticket=a", r.key, login); first <- c }()
	post("/save/wait?ticket=a", r.key, "")
	go func() {
		post("/save/wait?ticket=a", r.key, "")
		post("/save/done?ticket=a", r.key, "true")
	}()
	want(http.StatusNoContent, "", "/save?ticket=a", r.key, `{"forget":true}`)
	if c := <-first; c != http.StatusGatewayTimeout {
		t.Fatalf("앞선 요청이 결과를 가로챘다: %d", c)
	}
}
