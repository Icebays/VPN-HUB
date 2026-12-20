package core

import (
	"encoding/base64"
	"testing"
)

func TestParseWGConf(t *testing.T) {
	c, err := ParseWGConf(`[Interface]
# Surfshark JP
PrivateKey = YNXtAzepDqRv9H52osJVDQnznT5AL11eh9t6A1XGXHE=
Address = 10.14.0.2/16, fd00::2
DNS = 162.252.172.57, example.dns
MTU = 1380

[Peer]
PublicKey = S27UOJOd0db8/ItIrFRn4PAHmJy0UrG0XD/L9bx5FkU=
AllowedIPs = 0.0.0.0/0
Endpoint = jp-tok.prod.surfshark.com:51820
PersistentKeepalive = 25

[Peer]
PublicKey = ignored
`)
	if err != nil {
		t.Fatal(err)
	}
	if c.Endpoint != "jp-tok.prod.surfshark.com:51820" || c.MTU != 1380 || c.Keepalive != 25 {
		t.Errorf("parsed %+v", c)
	}
	if len(c.Address) != 2 || c.Address[1] != "fd00::2/128" || len(c.DNS) != 1 {
		t.Errorf("address/dns %v %v", c.Address, c.DNS)
	}
	if _, err := ParseWGConf("[Interface]\nPrivateKey = nope\n"); err == nil {
		t.Error("bad key accepted")
	}
}

func TestHopIdentity(t *testing.T) {
	u := &User{Name: "alice", UUID: "6f1f0c8e-6a54-4a43-9b52-1f0f3f7d2a10", SSKey: SSKey("2022-blake3-aes-128-gcm"), Password: "pw"}
	a, b := HopIdentity(u), HopIdentity(u)
	if a.UUID != b.UUID || a.SSKey != b.SSKey || a.Password != b.Password {
		t.Error("not stable")
	}
	if a.UUID == u.UUID || a.SSKey == u.SSKey || a.Password == u.Password || a.Name != "alice+hop" {
		t.Error("hop identity equals the user's")
	}
	raw, _ := base64.StdEncoding.DecodeString(a.SSKey)
	if len(raw) != 16 || len(a.UUID) != 36 || a.UUID[14] != '4' {
		t.Errorf("shape: %d %s", len(raw), a.UUID)
	}
}

func TestExitConf(t *testing.T) {
	var h *HopState
	if _, ok := h.ExitConf("nordvpn:1"); ok {
		t.Error("nil state")
	}
	h = &HopState{Surfshark: &SurfsharkAccount{PrivateKey: "k"}, Catalog: []HopLocation{{ID: "surfshark:jp-tok.prod.surfshark.com", Host: "jp-tok.prod.surfshark.com", PublicKey: "p"}}}
	c, ok := h.ExitConf("surfshark:jp-tok.prod.surfshark.com")
	if !ok || c.Endpoint != "jp-tok.prod.surfshark.com:51820" || c.Address[0] != "10.14.0.2/16" {
		t.Errorf("%v %+v", ok, c)
	}
	h.Peers = map[string]*HopPeer{"surfshark:jp-tok.prod.surfshark.com": {Host: "203.0.113.5"}}
	if c, _ := h.ExitConf("surfshark:jp-tok.prod.surfshark.com"); c.Endpoint != "203.0.113.5:51820" {
		t.Errorf("resolved endpoint %s", c.Endpoint)
	}
	if _, ok := h.ExitConf("nordvpn:1"); ok {
		t.Error("nord without account")
	}
}
