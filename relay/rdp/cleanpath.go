package main

import (
	"encoding/asn1"
	"errors"
)

// RDCleanPath: 브라우저는 TLS 소켓을 직접 열 수 없어서, X.224 협상과 TLS 를 중계가 대신하고
// 서버 인증서를 돌려준다. 규격은 IronRDP 의 ironrdp-rdcleanpath 크레이트를 따른다.
const cleanPathVersion = 3390

const (
	codeGeneral     = 1
	codeNegotiation = 2
	codeUnreachable = 103
	codeTLS         = 105
	// 16384~32767 은 중계 구현마다 뜻을 정하는 구간이다.
	codeCertChanged = 16384
	codeCertUnknown = 16385
)

type cleanPathErr struct {
	Code       int `asn1:"explicit,tag:0"`
	HTTPStatus int `asn1:"explicit,optional,tag:1"`
	WSAError   int `asn1:"explicit,optional,tag:2"`
	TLSAlert   int `asn1:"explicit,optional,tag:3"`
}

type cleanPathPDU struct {
	Version     int          `asn1:"explicit,tag:0"`
	Error       cleanPathErr `asn1:"explicit,optional,tag:1"`
	Destination string       `asn1:"explicit,optional,tag:2,utf8"`
	ProxyAuth   string       `asn1:"explicit,optional,tag:3,utf8"`
	ServerAuth  string       `asn1:"explicit,optional,tag:4,utf8"`
	Preconn     string       `asn1:"explicit,optional,tag:5,utf8"`
	X224        []byte       `asn1:"explicit,optional,tag:6"`
	CertChain   [][]byte     `asn1:"explicit,optional,tag:7"`
	ServerAddr  string       `asn1:"explicit,optional,tag:9,utf8"`
}

func parseRequest(b []byte) (*cleanPathPDU, error) {
	var p cleanPathPDU
	rest, err := asn1.Unmarshal(b, &p)
	if err != nil {
		return nil, err
	}
	if len(rest) != 0 {
		return nil, errors.New("요청 뒤에 남는 바이트가 있다")
	}
	if p.Version != cleanPathVersion || len(p.X224) == 0 {
		return nil, errors.New("지원하지 않는 RDCleanPath 요청이다")
	}
	return &p, nil
}

func encodeError(code int) []byte {
	b, _ := asn1.Marshal(cleanPathPDU{Version: cleanPathVersion, Error: cleanPathErr{Code: code}})
	return b
}
