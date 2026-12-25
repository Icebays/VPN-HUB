package ddns

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// ---- Alibaba Cloud DNS (Aliyun) ----
//
// Username is the AccessKey ID and Password the AccessKey Secret. The
// account's key signs each call (ACS3-HMAC-SHA256); the secret itself is
// never sent.

const aliVersion = "2015-01-09"

// aliError is what the API refused a call with.
type aliError struct{ Code, Message string }

func (e *aliError) Error() string {
	switch {
	case strings.HasPrefix(e.Code, "InvalidAccessKeyId"):
		return "阿里雲：AccessKey ID 不對，或者已停用"
	case strings.HasPrefix(e.Code, "SignatureDoesNotMatch"), strings.HasPrefix(e.Code, "IncompleteSignature"):
		return "阿里雲：AccessKey Secret 不對"
	case strings.HasPrefix(e.Code, "Forbidden"), strings.HasPrefix(e.Code, "NoPermission"):
		return "阿里雲：這個 AccessKey 沒有權限，請加上 AliyunDNSFullAccess"
	case strings.HasPrefix(e.Code, "InvalidTimeStamp"):
		return "阿里雲：伺服器時間不準，請先校正時間"
	}
	return fmt.Sprintf("阿里雲：%s（%s）", e.Message, e.Code)
}

// notZone: the call was fine, but the account has no such domain.
func (e *aliError) notZone() bool {
	return strings.HasPrefix(e.Code, "InvalidDomainName") || strings.HasPrefix(e.Code, "IncorrectDomainUser") ||
		strings.HasPrefix(e.Code, "DomainNotFound") || strings.HasPrefix(e.Code, "Forbidden.NotHichinaDomain")
}

// aliQuery is q sorted and escaped.
func aliQuery(q url.Values) string {
	return strings.ReplaceAll(q.Encode(), "+", "%20") // Encode sorts, and writes a plus as %2B
}

// aliSign returns the Authorization header for a POST without a body.
func aliSign(id, secret, host, action, version, date, nonce, query string) string {
	const signed = "host;x-acs-action;x-acs-content-sha256;x-acs-date;x-acs-signature-nonce;x-acs-version"
	empty := hex.EncodeToString(sha256.New().Sum(nil))
	canonical := strings.Join([]string{"POST", "/", query,
		"host:" + host, "x-acs-action:" + action, "x-acs-content-sha256:" + empty, "x-acs-date:" + date,
		"x-acs-signature-nonce:" + nonce, "x-acs-version:" + version, "", signed, empty}, "\n")
	sum := sha256.Sum256([]byte(canonical))
	m := hmac.New(sha256.New, []byte(secret))
	m.Write([]byte("ACS3-HMAC-SHA256\n" + hex.EncodeToString(sum[:])))
	return "ACS3-HMAC-SHA256 Credential=" + id + ",SignedHeaders=" + signed + ",Signature=" + hex.EncodeToString(m.Sum(nil))
}

func aliCall(ctx context.Context, c *http.Client, set core.DDNSSettings, action string, q url.Values, out any) error {
	query := aliQuery(q)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, AliyunAPI+"/?"+query, nil)
	if err != nil {
		return err
	}
	var nb [16]byte
	_, _ = rand.Read(nb[:])
	nonce, date := hex.EncodeToString(nb[:]), time.Now().UTC().Format("2006-01-02T15:04:05Z")
	id, secret := strings.TrimSpace(set.Username), strings.TrimSpace(set.Password)
	h := req.Header
	h.Set("Authorization", aliSign(id, secret, req.URL.Host, action, aliVersion, date, nonce, query))
	h.Set("x-acs-action", action)
	h.Set("x-acs-version", aliVersion)
	h.Set("x-acs-date", date)
	h.Set("x-acs-signature-nonce", nonce)
	h.Set("x-acs-content-sha256", hex.EncodeToString(sha256.New().Sum(nil)))
	h.Set("Accept", "application/json")
	h.Set("User-Agent", "vpnhub-ddns/1.0")
	resp, err := c.Do(req)
	if err != nil {
		return redact(err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if resp.StatusCode/100 != 2 {
		var e aliError
		if json.Unmarshal(b, &e) != nil || e.Code == "" {
			return fmt.Errorf("阿里雲回應 %s", resp.Status)
		}
		return &e
	}
	if out == nil {
		return nil
	}
	if err := json.Unmarshal(b, out); err != nil {
		return errors.New("阿里雲回應無效")
	}
	return nil
}

type aliRecord struct {
	RecordID string `json:"RecordId"`
	Value    string `json:"Value"`
	Line     string `json:"Line"`
	TTL      int    `json:"TTL"`
}

// aliFind finds the account's domain that name belongs to, and name's
// records of one type.
func aliFind(ctx context.Context, c *http.Client, set core.DDNSSettings, name, rec string) (zone string, recs []aliRecord, err error) {
	for _, z := range candidates(set) {
		var out struct {
			DomainRecords struct{ Record []aliRecord }
		}
		err := aliCall(ctx, c, set, "DescribeSubDomainRecords", url.Values{"SubDomain": {name}, "DomainName": {z}, "Type": {rec}, "PageSize": {"100"}}, &out)
		var e *aliError
		if errors.As(err, &e) && e.notZone() {
			continue
		}
		if err != nil {
			return "", nil, err
		}
		return z, out.DomainRecords.Record, nil
	}
	return "", nil, fmt.Errorf("阿里雲帳戶內找不到 %s 的域名", set.Domain)
}

func aliyun(ctx context.Context, c *http.Client, set core.DDNSSettings, rec, ip string) error {
	zone, recs, err := aliFind(ctx, c, set, set.Domain, rec)
	if err != nil {
		return err
	}
	q := url.Values{"RR": {below(set.Domain, zone)}, "Type": {rec}, "Value": {ip}}
	if len(recs) == 0 {
		q.Set("DomainName", zone)
		err = aliCall(ctx, c, set, "AddDomainRecord", q, nil)
	} else {
		use := recs[0]
		for _, r := range recs {
			if r.Line == "default" {
				use = r
				break
			}
		}
		if use.Value == ip {
			return nil
		}
		// Left out, these go back to their defaults.
		q.Set("RecordId", use.RecordID)
		if use.TTL > 0 {
			q.Set("TTL", fmt.Sprint(use.TTL))
		}
		if use.Line != "" {
			q.Set("Line", use.Line)
		}
		err = aliCall(ctx, c, set, "UpdateDomainRecord", q, nil)
	}
	var e *aliError
	if errors.As(err, &e) && e.Code == "DomainRecordDuplicate" {
		return nil // it points there already
	}
	return err
}
