package main

import (
	"encoding/json"
	"io"
	"net/http"
	"sync"
	"time"
)

// 저장한 로그인 정보를 창과 페이지 사이에서 넘긴다. 저장은 창이 키체인에 하고, 중계는 메모리에만 잠깐 둔다.
// 한 중계를 여러 기기가 함께 쓸 수 있어, 블록을 열 때마다 받은 번호표(ticket)로 짝을 맞춘다.

const (
	loginLifetime = time.Minute
	loginMax      = 4 << 10
)

type handoff struct {
	login []byte // 창이 맡긴 것. 페이지가 한 번 가져간다.
	until time.Time
	offer chan saveRequest
	done  chan bool // 창이 받아 간 요청의 결과를 보낼 곳
}

// 페이지가 저장해 달라고 한 것. 결과는 요청마다 따로 받아 앞선 요청과 섞이지 않게 한다.
type saveRequest struct {
	body []byte
	done chan bool
}

type handoffs struct {
	mu   sync.Mutex
	all  map[string]*handoff
	wait time.Duration
}

func (h *handoffs) get(ticket string) *handoff {
	h.mu.Lock()
	defer h.mu.Unlock()
	one := h.all[ticket]
	if one == nil {
		one = &handoff{offer: make(chan saveRequest)}
		h.all[ticket] = one
	}
	return one
}

func (r *relay) handleLogin(mux *http.ServeMux) {
	h := &handoffs{all: map[string]*handoff{}, wait: r.saveWait}
	handle := func(path string, run func(w http.ResponseWriter, q *http.Request, one *handoff, body []byte)) {
		mux.HandleFunc("POST "+path, func(w http.ResponseWriter, q *http.Request) {
			ticket := q.URL.Query().Get("ticket")
			if !r.authorized(q) || ticket == "" {
				http.Error(w, "forbidden", http.StatusForbidden)
				return
			}
			body, err := io.ReadAll(http.MaxBytesReader(w, q.Body, loginMax))
			if err != nil || len(body) > 0 && !json.Valid(body) {
				http.Error(w, "bad request", http.StatusBadRequest)
				return
			}
			run(w, q, h.get(ticket), body)
		})
	}
	// 창: 저장한 로그인 정보를 맡긴다.
	handle("/login", func(w http.ResponseWriter, _ *http.Request, one *handoff, body []byte) {
		h.mu.Lock()
		one.login, one.until = body, time.Now().Add(loginLifetime)
		h.mu.Unlock()
		time.AfterFunc(loginLifetime, func() {
			h.mu.Lock()
			defer h.mu.Unlock()
			if !time.Now().Before(one.until) {
				one.login = nil
			}
		})
		w.WriteHeader(http.StatusNoContent)
	})
	// 페이지: 맡긴 것을 한 번 가져간다.
	handle("/login/take", func(w http.ResponseWriter, _ *http.Request, one *handoff, _ []byte) {
		h.mu.Lock()
		login := one.login
		one.login = nil
		h.mu.Unlock()
		if len(login) == 0 {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write(login)
	})
	// 페이지: 저장해 달라고 하고 결과를 기다린다. 기다리는 창이 없으면 실패다.
	handle("/save", func(w http.ResponseWriter, q *http.Request, one *handoff, body []byte) {
		limit := time.After(h.wait)
		save := saveRequest{body, make(chan bool, 1)}
		ok := false
		select {
		case one.offer <- save:
			select {
			case ok = <-save.done:
			case <-limit:
			case <-q.Context().Done():
			}
		case <-limit:
		case <-q.Context().Done():
		}
		if !ok {
			http.Error(w, "not saved", http.StatusGatewayTimeout)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
	// 창: 페이지가 저장해 달라고 할 때까지 기다린다.
	handle("/save/wait", func(w http.ResponseWriter, q *http.Request, one *handoff, _ []byte) {
		select {
		case save := <-one.offer:
			h.mu.Lock()
			one.done = save.done
			h.mu.Unlock()
			w.Header().Set("Content-Type", "application/json")
			w.Write(save.body)
		case <-q.Context().Done():
		}
	})
	// 창: 저장한 결과를 알린다.
	handle("/save/done", func(w http.ResponseWriter, _ *http.Request, one *handoff, body []byte) {
		h.mu.Lock()
		if one.done != nil {
			one.done <- string(body) == "true"
			one.done = nil
		}
		h.mu.Unlock()
		w.WriteHeader(http.StatusNoContent)
	})
}
