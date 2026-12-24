package ddns

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// API endpoints, overridable for tests.
var (
	CloudflareAPI = "https://api.cloudflare.com/client/v4"
	DuckDNSURL    = "https://www.duckdns.org/update"
	Dynv6URL      = "https://dynv6.com/api/update"
	DNSPodAPI     = "https://dnsapi.cn"
	AliyunAPI     = "https://alidns.aliyuncs.com"
)

// send points set.Domain's record rec ("A" or "AAAA") at ip.
func send(ctx context.Context, c *http.Client, set core.DDNSSettings, rec, ip string) error {
	switch set.Provider {
	case "cloudflare":
		return cloudflare(ctx, c, set, rec, ip)
	case "duckdns":
		q := url.Values{"domains": {strings.TrimSuffix(set.Domain, ".duckdns.org")}, "token": {set.Token}}
		if rec == "A" {
			q.Set("ip", ip)
		} else {
			q.Set("ipv6", ip)
		}
		body, err := get(ctx, c, DuckDNSURL+"?"+q.Encode(), "", "")
		if err != nil {
			return err
		}
		if !strings.HasPrefix(strings.TrimSpace(body), "OK") {
			return errors.New("DuckDNS 拒絕更新（域名或 Token 不對）")
		}
		return nil
	case "dynv6":
		q := url.Values{"hostname": {set.Domain}, "token": {set.Token}}
		if rec == "A" {
			q.Set("ipv4", ip)
		} else {
			q.Set("ipv6", ip)
		}
		_, err := get(ctx, c, Dynv6URL+"?"+q.Encode(), "", "")
		return err
	case "noip", "dynu", "dyndns2":
		return dyndns2(ctx, c, set, rec, ip)
	case "dnspod":
		return dnspod(ctx, c, set, rec, ip)
	case "aliyun":
		return aliyun(ctx, c, set, rec, ip)
	case "custom":
		r := strings.NewReplacer("{ip}", url.QueryEscape(ip), "{type}", rec, "{domain}", url.QueryEscape(set.Domain))
		_, err := get(ctx, c, r.Replace(set.URL), set.Username, set.Password)
		return err
	}
	return fmt.Errorf("不支援的服務 %q", set.Provider)
}

// get fetches u and fails on a non-2xx answer.
func get(ctx context.Context, c *http.Client, u, user, pass string) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", "vpnhub-ddns/1.0")
	if user != "" {
		req.SetBasicAuth(user, pass)
	}
	resp, err := c.Do(req)
	if err != nil {
		return "", redact(err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(io.LimitReader(resp.Body, 64<<10))
	if resp.StatusCode/100 != 2 {
		return string(b), fmt.Errorf("伺服器回應 %s：%s", resp.Status, short(b))
	}
	return string(b), nil
}

// redact drops the URL (it can hold a token) from a client error.
func redact(err error) error {
	var ue *url.Error
	if errors.As(err, &ue) {
		return fmt.Errorf("無法連接 %s：%v", hostOf(ue.URL), ue.Err)
	}
	return err
}

func hostOf(u string) string {
	if p, err := url.Parse(u); err == nil {
		return p.Host
	}
	return "服務"
}

func short(b []byte) string {
	s := strings.TrimSpace(string(b))
	if len(s) > 160 {
		s = s[:160] + "…"
	}
	return s
}

// ---- DynDNS2 (No-IP, Dynu and others) ----

func dyndns2(ctx context.Context, c *http.Client, set core.DDNSSettings, rec, ip string) error {
	server := set.Server
	switch set.Provider {
	case "noip":
		server = "dynupdate.no-ip.com"
	case "dynu":
		server = "api.dynu.com"
	}
	base := server
	if !strings.Contains(base, "://") {
		base = "https://" + base
	}
	if !strings.Contains(strings.TrimPrefix(strings.TrimPrefix(base, "https://"), "http://"), "/") {
		base += "/nic/update"
	}
	key := "myip"
	if rec == "AAAA" {
		key = "myipv6"
	}
	body, err := get(ctx, c, base+"?"+url.Values{"hostname": {set.Domain}, key: {ip}}.Encode(), set.Username, set.Password)
	if err != nil {
		return err
	}
	code := strings.Fields(strings.TrimSpace(body))
	if len(code) > 0 && (code[0] == "good" || code[0] == "nochg") {
		return nil
	}
	reason := map[string]string{
		"badauth": "用戶名或密碼不對", "nohost": "帳戶內沒有這個域名", "notfqdn": "域名格式不對",
		"abuse": "帳戶被暫停（更新太頻密）", "badagent": "服務拒絕這個客戶端", "911": "服務暫時故障",
	}
	if len(code) > 0 {
		if r, ok := reason[code[0]]; ok {
			return errors.New(r)
		}
	}
	return fmt.Errorf("服務回應：%s", short([]byte(body)))
}

// ---- Cloudflare ----

type cfResp struct {
	Success bool `json:"success"`
	Errors  []struct {
		Code    int    `json:"code"`
		Message string `json:"message"`
	} `json:"errors"`
	Result json.RawMessage `json:"result"`
}

func cfCall(ctx context.Context, c *http.Client, token, method, path string, body any, out any) error {
	var rd io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		rd = bytes.NewReader(b)
	}
	req, err := http.NewRequestWithContext(ctx, method, CloudflareAPI+path, rd)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Content-Type", "application/json")
	resp, err := c.Do(req)
	if err != nil {
		return redact(err)
	}
	defer resp.Body.Close()
	var r cfResp
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&r); err != nil {
		return fmt.Errorf("Cloudflare 回應 %s", resp.Status)
	}
	if !r.Success {
		if len(r.Errors) > 0 {
			return fmt.Errorf("Cloudflare：%s", r.Errors[0].Message)
		}
		return fmt.Errorf("Cloudflare 回應 %s", resp.Status)
	}
	if out != nil {
		return json.Unmarshal(r.Result, out)
	}
	return nil
}

func cfZone(ctx context.Context, c *http.Client, set core.DDNSSettings) (string, error) {
	for _, z := range candidates(set) {
		var res []struct {
			ID string `json:"id"`
		}
		if err := cfCall(ctx, c, set.Token, http.MethodGet, "/zones?"+url.Values{"name": {z}}.Encode(), nil, &res); err != nil {
			return "", err
		}
		if len(res) > 0 {
			return res[0].ID, nil
		}
	}
	return "", fmt.Errorf("Cloudflare 帳戶內找不到 %s 的區域（Token 需要 Zone:Read 和 DNS:Edit 權限）", set.Domain)
}

func cloudflare(ctx context.Context, c *http.Client, set core.DDNSSettings, rec, ip string) error {
	zoneID, err := cfZone(ctx, c, set)
	if err != nil {
		return err
	}
	var recs []struct {
		ID      string `json:"id"`
		Content string `json:"content"`
	}
	q := url.Values{"type": {rec}, "name": {set.Domain}}
	if err := cfCall(ctx, c, set.Token, http.MethodGet, "/zones/"+zoneID+"/dns_records?"+q.Encode(), nil, &recs); err != nil {
		return err
	}
	if len(recs) == 0 {
		return cfCall(ctx, c, set.Token, http.MethodPost, "/zones/"+zoneID+"/dns_records",
			map[string]any{"type": rec, "name": set.Domain, "content": ip, "ttl": 60, "proxied": false}, nil)
	}
	if recs[0].Content == ip {
		return nil
	}
	return cfCall(ctx, c, set.Token, http.MethodPatch, "/zones/"+zoneID+"/dns_records/"+recs[0].ID,
		map[string]any{"content": ip}, nil)
}

// candidates lists the zones Domain may belong to, longest first
// ("a.b.example.com" -> "a.b.example.com", "b.example.com", "example.com").
func candidates(set core.DDNSSettings) []string {
	if set.Zone != "" {
		return []string{strings.TrimSuffix(set.Zone, ".")}
	}
	labels := strings.Split(strings.TrimSuffix(set.Domain, "."), ".")
	var out []string
	for i := 0; i+2 <= len(labels); i++ {
		out = append(out, strings.Join(labels[i:], "."))
	}
	return out
}

// ---- DNSPod (Tencent Cloud) ----

type dpStatus struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

func dpCall(ctx context.Context, c *http.Client, action string, form url.Values, out any) (dpStatus, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, DNSPodAPI+"/"+action, strings.NewReader(form.Encode()))
	if err != nil {
		return dpStatus{}, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("User-Agent", "vpnhub-ddns/1.0 (https://github.com/icebays/vpn-hub)")
	resp, err := c.Do(req)
	if err != nil {
		return dpStatus{}, redact(err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	var head struct {
		Status dpStatus `json:"status"`
	}
	if err := json.Unmarshal(b, &head); err != nil {
		return dpStatus{}, fmt.Errorf("DNSPod 回應 %s", resp.Status)
	}
	if out != nil {
		_ = json.Unmarshal(b, out)
	}
	return head.Status, nil
}

// dpZone splits Domain into the DNSPod domain and the name below it, and
// returns what every call about it starts with.
func dpZone(set core.DDNSSettings) (zone string, form func(kv ...string) url.Values, err error) {
	zone = set.Zone
	if zone == "" {
		labels := strings.Split(set.Domain, ".")
		if len(labels) < 2 {
			return "", nil, errors.New("DNSPod：域名格式不對")
		}
		zone = strings.Join(labels[len(labels)-2:], ".")
	}
	return zone, func(kv ...string) url.Values {
		f := url.Values{"login_token": {set.Token}, "format": {"json"}, "domain": {zone}}
		for i := 0; i+1 < len(kv); i += 2 {
			f.Set(kv[i], kv[i+1])
		}
		return f
	}, nil
}

// below is the part of name under zone, "@" for the zone itself.
func below(name, zone string) string {
	if sub := strings.TrimSuffix(strings.TrimSuffix(name, zone), "."); sub != "" {
		return sub
	}
	return "@"
}

func dnspod(ctx context.Context, c *http.Client, set core.DDNSSettings, rec, ip string) error {
	zone, form, err := dpZone(set)
	if err != nil {
		return err
	}
	sub := below(set.Domain, zone)
	var list struct {
		Records []struct {
			ID    string `json:"id"`
			Value string `json:"value"`
		} `json:"records"`
	}
	st, err := dpCall(ctx, c, "Record.List", form("sub_domain", sub, "record_type", rec), &list)
	if err != nil {
		return err
	}
	switch {
	case st.Code == "1" && len(list.Records) > 0:
		if list.Records[0].Value == ip {
			return nil
		}
		st, err = dpCall(ctx, c, "Record.Modify", form("record_id", list.Records[0].ID, "sub_domain", sub,
			"record_type", rec, "record_line", "默认", "value", ip), nil)
	case st.Code == "1" || st.Code == "10": // 10: no records yet
		st, err = dpCall(ctx, c, "Record.Create", form("sub_domain", sub, "record_type", rec, "record_line", "默认", "value", ip), nil)
	}
	if err != nil {
		return err
	}
	if st.Code != "1" {
		return fmt.Errorf("DNSPod：%s", st.Message)
	}
	return nil
}
