package ddns

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"testing"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// The example of Alibaba Cloud's documentation ("V3 request structure and
// signature", fixed parameters).
func TestAliyunSignature(t *testing.T) {
	q := aliQuery(url.Values{"RegionId": {"cn-shanghai"}, "ImageId": {"win2019_1809_x64_dtc_zh-cn_40G_alibase_20230811.vhd"}})
	got := aliSign("YourAccessKeyId", "YourAccessKeySecret", "ecs.cn-shanghai.aliyuncs.com", "RunInstances", "2014-05-26",
		"2023-10-26T10:22:32Z", "3156853299f313e23d1673dc12e1703d", q)
	const want = "Signature=06563a9e1b43f5dfe96b81484da74bceab24a1d853912eee15083a6f0f3283c0"
	if !strings.HasSuffix(got, want) {
		t.Fatalf("got %s", got)
	}
	if q := aliQuery(url.Values{"a": {"x y+z*~/@"}}); q != "a=x%20y%2Bz%2A~%2F%40" {
		t.Fatalf("escaping: %s", q)
	}
}

// fakeAli holds the domain example.com.cn of the key id/secret.
type fakeAli struct {
	sync.Mutex
	recs map[string]url.Values // by RecordId
	n    int
}

func (f *fakeAli) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	f.Lock()
	defer f.Unlock()
	refuse := func(code string) {
		w.WriteHeader(400)
		_ = json.NewEncoder(w).Encode(map[string]string{"Code": code, "Message": "no"})
	}
	h, action := r.Header, r.Header.Get("x-acs-action")
	id := regexp.MustCompile(`Credential=([^,]*)`).FindStringSubmatch(h.Get("Authorization"))
	if r.Method != "POST" || id == nil || id[1] != "id" {
		refuse("InvalidAccessKeyId.NotFound")
		return
	}
	if h.Get("Authorization") != aliSign("id", "secret", r.Host, action, h.Get("x-acs-version"), h.Get("x-acs-date"), h.Get("x-acs-signature-nonce"), r.URL.RawQuery) {
		refuse("SignatureDoesNotMatch")
		return
	}
	q := r.URL.Query()
	if d := q.Get("DomainName"); d != "" && d != "example.com.cn" {
		refuse("InvalidDomainName.NoExist")
		return
	}
	switch action {
	case "DescribeSubDomainRecords":
		list := []map[string]any{}
		for id, v := range f.recs {
			if v.Get("RR")+".example.com.cn" == q.Get("SubDomain") && v.Get("Type") == q.Get("Type") {
				list = append(list, map[string]any{"RecordId": id, "Value": v.Get("Value"), "Line": v.Get("Line"), "TTL": 1200})
			}
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"DomainRecords": map[string]any{"Record": list}})
	case "AddDomainRecord":
		f.n++
		q.Set("Line", "default")
		f.recs[fmt.Sprint(f.n)] = q
		_ = json.NewEncoder(w).Encode(map[string]any{"RecordId": fmt.Sprint(f.n)})
	case "UpdateDomainRecord":
		f.recs[q.Get("RecordId")] = q
		_, _ = w.Write([]byte("{}"))
	case "DeleteDomainRecord":
		delete(f.recs, q.Get("RecordId"))
		_, _ = w.Write([]byte("{}"))
	}
}

func TestAliyun(t *testing.T) {
	f := &fakeAli{recs: map[string]url.Values{}}
	srv := httptest.NewServer(f)
	defer srv.Close()
	AliyunAPI = srv.URL
	ctx := context.Background()
	set := core.DDNSSettings{Enabled: true, Provider: "aliyun", Domain: "hk.vpn.example.com.cn", Username: "id", Password: "secret"}
	if err := Validate(set); err != nil {
		t.Fatal(err)
	}
	for _, ip := range []string{"203.0.113.1", "203.0.113.1", "203.0.113.2"} {
		if err := send(ctx, srv.Client(), set, "A", ip); err != nil {
			t.Fatal(err)
		}
	}
	if err := send(ctx, srv.Client(), set, "AAAA", "2001:db8::1"); err != nil {
		t.Fatal(err)
	}
	if len(f.recs) != 2 || f.recs["1"].Get("Value") != "203.0.113.2" || f.recs["1"].Get("TTL") != "1200" || f.recs["1"].Get("RR") != "hk.vpn" || f.recs["2"].Get("Value") != "2001:db8::1" {
		t.Fatalf("records %v", f.recs)
	}
	remove, err := SetTXT(ctx, set, "_acme-challenge.hk.vpn.example.com.cn", "a+b/c=")
	if err != nil || f.recs["3"].Get("RR") != "_acme-challenge.hk.vpn" || f.recs["3"].Get("Value") != "a+b/c=" {
		t.Fatalf("%v %v", err, f.recs)
	}
	if err := remove(ctx); err != nil || len(f.recs) != 2 {
		t.Fatalf("%v %v", err, f.recs)
	}
	for _, c := range []struct{ id, secret, domain, want string }{
		{"other", "secret", "vpn.example.com.cn", "AccessKey ID"},
		{"id", "wrong", "vpn.example.com.cn", "AccessKey Secret"},
		{"id", "secret", "vpn.example.org", "找不到"},
	} {
		set.Username, set.Password, set.Domain = c.id, c.secret, c.domain
		err := send(ctx, srv.Client(), set, "A", "203.0.113.3")
		if err == nil || !strings.Contains(err.Error(), c.want) || strings.Contains(err.Error(), "wrong") {
			t.Errorf("%+v: %v", c, err)
		}
	}
}
