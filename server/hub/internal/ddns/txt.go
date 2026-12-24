package ddns

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// TXTProviders can also hold the TXT record that proves a domain is yours
// (Let's Encrypt's DNS check).
var TXTProviders = []string{"cloudflare", "dnspod", "aliyun", "duckdns"}

// CanTXT reports whether SetTXT works with provider.
func CanTXT(provider string) bool {
	for _, p := range TXTProviders {
		if p == provider {
			return true
		}
	}
	return false
}

// SetTXT adds the TXT record name (below set.Domain) and returns what
// removes it again.
func SetTXT(ctx context.Context, set core.DDNSSettings, name, value string) (remove func(context.Context) error, err error) {
	c := &http.Client{Timeout: 30 * time.Second}
	if z := strings.TrimSuffix(set.Zone, "."); z != "" && set.Domain != z && !strings.HasSuffix(set.Domain, "."+z) {
		set.Zone = "" // the zone of another domain
	}
	switch set.Provider {
	case "cloudflare":
		zone, err := cfZone(ctx, c, set)
		if err != nil {
			return nil, err
		}
		var r struct {
			ID string `json:"id"`
		}
		if err := cfCall(ctx, c, set.Token, http.MethodPost, "/zones/"+zone+"/dns_records",
			map[string]any{"type": "TXT", "name": name, "content": value, "ttl": 60}, &r); err != nil {
			return nil, err
		}
		return func(ctx context.Context) error {
			return cfCall(ctx, c, set.Token, http.MethodDelete, "/zones/"+zone+"/dns_records/"+r.ID, nil, nil)
		}, nil
	case "dnspod":
		zone, form, err := dpZone(set)
		if err != nil {
			return nil, err
		}
		var out struct {
			Record struct {
				ID any `json:"id"`
			} `json:"record"`
		}
		st, err := dpCall(ctx, c, "Record.Create", form("sub_domain", below(name, zone), "record_type", "TXT", "record_line", "默认", "value", value), &out)
		if err != nil {
			return nil, err
		}
		if st.Code != "1" {
			return nil, fmt.Errorf("DNSPod：%s", st.Message)
		}
		return func(ctx context.Context) error {
			_, err := dpCall(ctx, c, "Record.Remove", form("record_id", fmt.Sprint(out.Record.ID)), nil)
			return err
		}, nil
	case "aliyun":
		zone, _, err := aliFind(ctx, c, set, name, "TXT")
		if err != nil {
			return nil, err
		}
		var r aliRecord
		if err := aliCall(ctx, c, set, "AddDomainRecord", url.Values{"DomainName": {zone}, "RR": {below(name, zone)}, "Type": {"TXT"}, "Value": {value}}, &r); err != nil {
			return nil, err
		}
		return func(ctx context.Context) error {
			return aliCall(ctx, c, set, "DeleteDomainRecord", url.Values{"RecordId": {r.RecordID}}, nil)
		}, nil
	case "duckdns":
		// One TXT record for the whole name, whatever is asked below it.
		sub := strings.TrimSuffix(set.Domain, ".duckdns.org")
		q := url.Values{"domains": {sub[strings.LastIndex(sub, ".")+1:]}, "token": {set.Token}, "txt": {value}}
		call := func(ctx context.Context) error {
			body, err := get(ctx, c, DuckDNSURL+"?"+q.Encode(), "", "")
			if err == nil && !strings.HasPrefix(strings.TrimSpace(body), "OK") {
				err = errors.New("DuckDNS 拒絕更新（域名或 Token 不對）")
			}
			return err
		}
		if err := call(ctx); err != nil {
			return nil, err
		}
		return func(ctx context.Context) error { q.Set("clear", "true"); return call(ctx) }, nil
	}
	return nil, fmt.Errorf("不支援的服務 %q", set.Provider)
}
