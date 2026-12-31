// rdp-relay 는 브라우저 블록의 IronRDP 와 RDP 서버 하나를 잇는 로컬 중계다(시제품).
package main

import (
	"embed"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

//go:embed web
var embedded embed.FS

// 띄운 쪽이 없어졌다 다시 와도 이어 쓸 수 있게 주소와 확인받은 지문을 적는다.
// 주소에 열쇠가 있으므로 본인만 읽게 한다(CreateTemp 는 0600 으로 만든다).
func saveState(path, url, cert string) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".relay-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(map[string]string{"url": url, "cert": cert})
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}

func main() {
	target := flag.String("target", "", "RDP 서버(host 또는 host:port)")
	web := flag.String("web", "", "페이지 폴더(개발용). 없으면 실행 파일에 든 것을 쓴다")
	pin := flag.String("pin", "", "허용할 서버 인증서의 SHA-256(16진수)")
	watch := flag.Bool("exit-with-stdin", false, "표준 입력이 닫히면 끝낸다")
	state := flag.String("state", "", "주소와 확인받은 인증서 지문을 적을 파일")
	idle := flag.Duration("idle", 0, "페이지와 접속이 이 시간 동안 없으면 끝낸다(0: 끝내지 않는다)")
	flag.Parse()
	// 띄운 쪽이 먼저 없어져 출력이 막혀도 접속을 이어 간다.
	signal.Ignore(syscall.SIGPIPE)
	if *target == "" {
		fmt.Fprintln(os.Stderr, "--target 이 필요하다")
		os.Exit(2)
	}
	addr := *target
	if _, _, err := net.SplitHostPort(addr); err != nil {
		addr = net.JoinHostPort(strings.Trim(addr, "[]"), "3389")
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	pages, _ := fs.Sub(embedded, "web")
	if *web != "" {
		pages = os.DirFS(*web)
	}
	r := newRelay(addr, ln.Addr().String(), strings.ToLower(*pin), pages)
	out := json.NewEncoder(os.Stdout)
	// 열쇠는 # 뒤에 두어 HTTP 요청과 Referer 에 실리지 않게 한다.
	url := r.origin + "/#" + r.key
	if *state != "" {
		if err := saveState(*state, url, r.pin); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	}
	r.onCert = func(sum string) {
		out.Encode(map[string]string{"cert": sum})
		if *state != "" {
			if err := saveState(*state, url, sum); err != nil {
				log.Printf("지문을 저장하지 못했다: %v", err)
			}
		}
	}
	r.onQuit = func() {
		time.Sleep(100 * time.Millisecond) // 응답을 보낼 틈
		os.Exit(0)
	}
	if *idle > 0 {
		go func() {
			for !r.idleFor(*idle) {
				time.Sleep(*idle / 10)
			}
			os.Exit(0)
		}()
	}
	if *watch {
		go func() {
			io.Copy(io.Discard, os.Stdin)
			os.Exit(0)
		}()
	}
	out.Encode(map[string]string{"url": url})
	if err := http.Serve(ln, r.handler()); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
