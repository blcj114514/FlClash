package core

import (
	"encoding/binary"
	"testing"

	"github.com/metacubex/http"
)

func TestStunPacketRoundTripAndXorMappedParse(t *testing.T) {
	txID := []byte{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12}
	req := buildStunBindingRequest(txID)
	if len(req) != 20 {
		t.Fatalf("expected 20-byte request, got %d", len(req))
	}
	if binary.BigEndian.Uint16(req[0:2]) != 0x0001 {
		t.Fatalf("unexpected STUN message type")
	}
	if binary.BigEndian.Uint32(req[4:8]) != stunMagicCookie {
		t.Fatalf("unexpected magic cookie")
	}

	// Build a valid RFC 5389 Binding Success Response with XOR-MAPPED-ADDRESS 203.0.113.42:54321
	resp := make([]byte, 32)
	binary.BigEndian.PutUint16(resp[0:2], 0x0101)
	binary.BigEndian.PutUint16(resp[2:4], 12)
	binary.BigEndian.PutUint32(resp[4:8], stunMagicCookie)
	copy(resp[8:20], txID)
	binary.BigEndian.PutUint16(resp[20:22], 0x0020) // XOR-MAPPED-ADDRESS
	binary.BigEndian.PutUint16(resp[22:24], 8)
	resp[25] = 0x01 // IPv4
	binary.BigEndian.PutUint16(resp[26:28], uint16(54321)^uint16(stunMagicCookie>>16))
	rawIP := uint32(203)<<24 | uint32(0)<<16 | uint32(113)<<8 | uint32(42)
	binary.BigEndian.PutUint32(resp[28:32], rawIP^stunMagicCookie)

	ip, port, ok := parseStunMappedAddress(resp, txID)
	if !ok {
		t.Fatalf("expected valid parse")
	}
	if ip != "203.0.113.42" || port != 54321 {
		t.Fatalf("expected 203.0.113.42:54321, got %s:%d", ip, port)
	}

	// Wrong transaction ID must be rejected
	wrongTx := []byte{9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9}
	if _, _, ok := parseStunMappedAddress(resp, wrongTx); ok {
		t.Fatalf("expected mismatched txID to fail")
	}
}

func TestClassifyNatMapping(t *testing.T) {
	if got := classifyNatMapping("1.2.3.4:1000", "1.2.3.4:1000", true, true); got != natTypeCone {
		t.Fatalf("expected cone, got %s", got)
	}
	if got := classifyNatMapping("1.2.3.4:1000", "1.2.3.4:2000", true, true); got != natTypeSymmetric {
		t.Fatalf("expected symmetric, got %s", got)
	}
	if got := classifyNatMapping("1.2.3.4:1000", "", true, false); got != natTypeSingleServer {
		t.Fatalf("expected single-server (never false cone), got %s", got)
	}
	if got := classifyNatMapping("", "", false, false); got != natTypeUdpBlocked {
		t.Fatalf("expected udp-blocked, got %s", got)
	}
}

func TestClassifyChatGptSentinel(t *testing.T) {
	// Clean / full trust PoW (e.g. 0fffff, no turnstile)
	clean := classifyChatGptSentinel(200, `{"persona":"chatgpt-noauth","force_login":false,"turnstile":{"required":false},"proofofwork":{"required":true,"difficulty":"0fffff"}}`, "US", 120)
	if clean.Status != "full" || clean.PowDifficultyRank != 4 {
		t.Fatalf("expected full rank 4, got status=%s rank=%d", clean.Status, clean.PowDifficultyRank)
	}

	// Login alone is not a full-capability result.
	elevated := classifyChatGptSentinel(200, `{"persona":"chatgpt-noauth","force_login":true,"turnstile":{"required":true},"proofofwork":{"required":true,"difficulty":"06286c"}}`, "US", 150)
	if elevated.Status != "auth-required" || elevated.PowDifficultyRank != 4 {
		t.Fatalf("expected auth-required rank 4, got status=%s rank=%d", elevated.Status, elevated.PowDifficultyRank)
	}

	// Hard PoW target 000032 -> strong silent-degrade signal
	degraded := classifyChatGptSentinel(200, `{"persona":"chatgpt-noauth","force_login":true,"turnstile":{"required":true},"proofofwork":{"required":true,"difficulty":"000032"}}`, "US", 200)
	if degraded.Status != "degraded" || degraded.PowDifficultyRank != 1 {
		t.Fatalf("expected degraded rank 1, got status=%s rank=%d", degraded.Status, degraded.PowDifficultyRank)
	}

	// 401 graceful fallback
	auth := classifyChatGptSentinel(401, `{"detail":"Unauthorized"}`, "JP", 90)
	if auth.Status != "auth-required" || !auth.ForceLogin {
		t.Fatalf("expected auth-required, got %+v", auth)
	}
}

func TestSentinelDoesNotTreatUnknownPayloadAsFull(t *testing.T) {
	for _, body := range []string{`{}`, `null`, `{"proofofwork":{"required":true,"difficulty":"invalid"}}`} {
		if got := classifyChatGptSentinel(200, body, "US", 10); got.Status == "full" {
			t.Fatalf("unrecognized payload %s reported as full", body)
		}
	}
	if got := classifyChatGptSentinel(200, `{"proofofwork":{"required":false},"turnstile":{"required":true}}`, "US", 10); got.Status != "elevated" {
		t.Fatalf("Turnstile alone reported as %s", got.Status)
	}
}

func TestClassifyAnthropicApiStatus(t *testing.T) {
	okRes := &ProbeResult{StatusCode: http.StatusUnauthorized, Body: `{"type":"error","error":{"type":"authentication_error","message":"x-api-key header is required"}}`}
	if got := classifyAnthropicApiStatus(okRes, "US"); got != serviceAvailable {
		t.Fatalf("expected available for 401 auth gate in US, got %s", got)
	}

	blockedRes := &ProbeResult{StatusCode: http.StatusForbidden, Body: `{"error":{"type":"permission_error","message":"Access denied"}}`}
	if got := classifyAnthropicApiStatus(blockedRes, "US"); got != serviceBlocked {
		t.Fatalf("expected blocked for 403 permission_error in US, got %s", got)
	}

	if got := classifyAnthropicApiStatus(okRes, "HK"); got != serviceUnsupportedRegion {
		t.Fatalf("expected unsupported-region for HK, got %s", got)
	}
}

func TestEvaluateGoogleCnRedirect(t *testing.T) {
	// US exit redirected to HK/CN by YouTube -> Google 送中!
	hit := evaluateGoogleCnRedirect("US", "HK", "USA", "https://www.google.com/")
	if !hit.RedirectedToCn {
		t.Fatalf("expected Google 送中 to trigger for US exit with YouTube=HK")
	}

	// Clean US exit with US YouTube/Gemini -> clean
	clean := evaluateGoogleCnRedirect("US", "US", "USA", "https://www.google.com/")
	if clean.RedirectedToCn {
		t.Fatalf("expected clean US exit, got %+v", clean)
	}

	// Genuine HK exit should not be falsely flagged as 送中
	hk := evaluateGoogleCnRedirect("HK", "HK", "HKG", "https://www.google.com.hk/")
	if hk.RedirectedToCn {
		t.Fatalf("expected genuine HK exit not to trigger 送中")
	}
}
