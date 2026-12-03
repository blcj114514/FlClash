package core

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net"
	"net/netip"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/metacubex/http"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

const (
	stunMagicCookie uint32 = 0x2112A442

	natTypeCone           = "cone"
	natTypeSymmetric      = "symmetric"
	natTypeSingleServer   = "single-server"
	natTypeUdpBlocked     = "udp-blocked"
	natTypeUdpUnsupported = "udp-unsupported"
	natTypeUnknown        = "unknown"
)

type stunServerTarget struct {
	Host string
	Port int
}

var defaultStunTargets = []stunServerTarget{
	{Host: "stun.cloudflare.com", Port: 3478},
	{Host: "stun.miwifi.com", Port: 3478},
	{Host: "stun.l.google.com", Port: 19302},
	{Host: "stun.sipgate.net", Port: 3478},
}

type UdpNatProbeParams struct {
	ProxyName string `json:"proxy-name"`
	Timeout   int64  `json:"timeout"`
}

type UdpNatProbeResult struct {
	NatType        string   `json:"nat-type"`
	UdpSupported   bool     `json:"udp-supported"`
	MappedAddress1 string   `json:"mapped-address-1,omitempty"`
	MappedAddress2 string   `json:"mapped-address-2,omitempty"`
	Server1        string   `json:"server-1,omitempty"`
	Server2        string   `json:"server-2,omitempty"`
	Delay          int64    `json:"delay,omitempty"`
	Chains         []string `json:"chains,omitempty"`
	Error          string   `json:"error,omitempty"`
}

type AiRiskProbeParams struct {
	ProxyName   string `json:"proxy-name"`
	ExitCountry string `json:"exit-country"`
	Timeout     int64  `json:"timeout"`
}

type ChatGptRiskResult struct {
	Status            string `json:"status"`
	Persona           string `json:"persona,omitempty"`
	PowRequired       bool   `json:"pow-required"`
	PowDifficulty     string `json:"pow-difficulty,omitempty"`
	PowDifficultyRank int    `json:"pow-difficulty-rank"`
	TurnstileRequired bool   `json:"turnstile-required"`
	ForceLogin        bool   `json:"force-login"`
	Region            string `json:"region,omitempty"`
	Delay             int64  `json:"delay,omitempty"`
}

type ClaudeRiskResult struct {
	Status     string `json:"status"`
	Region     string `json:"region,omitempty"`
	HttpStatus int    `json:"http-status,omitempty"`
	Detail     string `json:"detail,omitempty"`
	Delay      int64  `json:"delay,omitempty"`
}

type GoogleRegionResult struct {
	RedirectedToCn bool   `json:"redirected-to-cn"`
	ExitCountry    string `json:"exit-country,omitempty"`
	YoutubeRegion  string `json:"youtube-region,omitempty"`
	GeminiRegion   string `json:"gemini-region,omitempty"`
	GoogleDomain   string `json:"google-domain,omitempty"`
	Detail         string `json:"detail,omitempty"`
}

type AiDevServiceItem struct {
	ID         string `json:"id"`
	Status     string `json:"status"`
	HttpStatus int    `json:"http-status,omitempty"`
	Delay      int64  `json:"delay,omitempty"`
	Detail     string `json:"detail,omitempty"`
}

type AiRiskProbeResult struct {
	ChatGpt     ChatGptRiskResult  `json:"chatgpt"`
	Claude      ClaudeRiskResult   `json:"claude"`
	Google      GoogleRegionResult `json:"google"`
	DevServices []AiDevServiceItem `json:"dev-services"`
	CheckedAt   int64              `json:"checked-at"`
}

// handleProbeUdpNat runs dual-server RFC 5389 STUN over the actual mihomo proxy
// outbound (never bypassing via local OS UDP sockets) to measure true proxy UDP
// availability and Cone vs Symmetric NAT behavior.
func handleProbeUdpNat(params *UdpNatProbeParams) *UdpNatProbeResult {
	timeout := timeoutFromMillis(params.Timeout, 5*time.Second)
	ctx, cancel := context.WithTimeout(context.Background(), timeout*2)
	defer cancel()

	if err := awaitTunnel(ctx); err != nil {
		return &UdpNatProbeResult{NatType: natTypeUnknown, Error: err.Error()}
	}

	resolved := make([]struct {
		target stunServerTarget
		addr   netip.Addr
	}, 0, len(defaultStunTargets))

	for _, target := range defaultStunTargets {
		addr, err := resolveStunIPv4(ctx, target.Host)
		if err != nil || !addr.Is4() {
			continue
		}
		resolved = append(resolved, struct {
			target stunServerTarget
			addr   netip.Addr
		}{target: target, addr: addr})
	}
	if len(resolved) == 0 {
		return &UdpNatProbeResult{
			NatType: natTypeUnknown,
			Error:   "failed to resolve STUN servers",
		}
	}

	firstMeta := &constant.Metadata{
		NetWork: constant.UDP,
		Type:    constant.INNER,
		DNSMode: constant.DNSNormal,
		Process: constant.MihomoName,
		Host:    resolved[0].target.Host,
		DstIP:   resolved[0].addr,
		DstPort: uint16(resolved[0].target.Port),
	}

	var proxy constant.Proxy
	if params.ProxyName != "" {
		proxy = lookupProxy(params.ProxyName)
		if proxy == nil {
			return &UdpNatProbeResult{
				NatType: natTypeUnknown,
				Error:   fmt.Sprintf("proxy %q not found", params.ProxyName),
			}
		}
	} else {
		var err error
		proxy, err = tunnel.ResolveRoute(firstMeta)
		if err != nil || proxy == nil {
			return &UdpNatProbeResult{
				NatType: natTypeUnknown,
				Error:   "failed to resolve active UDP route",
			}
		}
	}

	// Unwrap groups to check the leaf outbound's actual UDP support.
	leaf := unwrapLeafProxy(proxy, firstMeta)
	if leaf == nil || !leaf.SupportUDP() {
		chains := []string{proxy.Name()}
		if leaf != nil && leaf.Name() != proxy.Name() {
			chains = []string{leaf.Name(), proxy.Name()}
		}
		return &UdpNatProbeResult{
			NatType:      natTypeUdpUnsupported,
			UdpSupported: false,
			Chains:       chains,
		}
	}

	start := time.Now()
	pc, err := proxy.ListenPacketContext(ctx, firstMeta)
	if err != nil {
		return &UdpNatProbeResult{
			NatType:      natTypeUdpBlocked,
			UdpSupported: true,
			Chains:       []string{leaf.Name()},
			Error:        err.Error(),
		}
	}
	defer func() {
		_ = pc.Close()
	}()

	chains := []string(pc.Chains())
	if len(chains) == 0 {
		chains = []string{leaf.Name()}
	}

	perServerTimeout := min(timeout, 2500*time.Millisecond)
	var (
		mapped1, mapped2  string
		server1, server2  string
		firstRemote       netip.AddrPort
		firstOk, secondOk bool
		firstDelay        int64
	)

	for _, entry := range resolved {
		if ctx.Err() != nil {
			break
		}
		remote := netip.AddrPortFrom(entry.addr, uint16(entry.target.Port))
		if remote == firstRemote {
			continue
		}
		deadline, _ := ctx.Deadline()
		udpAddr := net.UDPAddrFromAddrPort(remote)
		probeStart := time.Now()
		ip, port, ok := stunExchangeOnConn(pc, udpAddr, min(perServerTimeout, time.Until(deadline)))
		if !ok {
			continue
		}
		mapped := net.JoinHostPort(ip, strconv.Itoa(int(port)))
		serverLabel := fmt.Sprintf("%s:%d", entry.target.Host, entry.target.Port)
		if !firstOk {
			firstOk = true
			firstRemote = remote
			mapped1 = mapped
			server1 = serverLabel
			firstDelay = time.Since(probeStart).Milliseconds()
		} else if serverLabel != server1 {
			secondOk = true
			mapped2 = mapped
			server2 = serverLabel
			break
		}
	}

	delay := firstDelay
	if delay == 0 && firstOk {
		delay = time.Since(start).Milliseconds()
	}

	return &UdpNatProbeResult{
		NatType:        classifyNatMapping(mapped1, mapped2, firstOk, secondOk),
		UdpSupported:   true,
		MappedAddress1: mapped1,
		MappedAddress2: mapped2,
		Server1:        server1,
		Server2:        server2,
		Delay:          delay,
		Chains:         chains,
	}
}

func unwrapLeafProxy(proxy constant.Proxy, meta *constant.Metadata) constant.Proxy {
	current := proxy
	for depth := 0; depth < 16 && current != nil; depth++ {
		next := current.Unwrap(meta, false)
		if next == nil || next == current {
			return current
		}
		current = next
	}
	return current
}

func resolveStunIPv4(ctx context.Context, host string) (netip.Addr, error) {
	resolveCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	if addr, err := resolver.ResolveIPv4(resolveCtx, host); err == nil && addr.Is4() {
		return addr, nil
	}
	ips, err := net.DefaultResolver.LookupNetIP(resolveCtx, "ip4", host)
	if err != nil || len(ips) == 0 {
		return netip.Addr{}, fmt.Errorf("resolve %s: %w", host, err)
	}
	return ips[0].Unmap(), nil
}

func stunExchangeOnConn(pc constant.PacketConn, remote *net.UDPAddr, timeout time.Duration) (string, uint16, bool) {
	txID := make([]byte, 12)
	if _, err := rand.Read(txID); err != nil {
		return "", 0, false
	}
	packet := buildStunBindingRequest(txID)
	deadline := time.Now().Add(timeout)
	_ = pc.SetDeadline(deadline)

	if _, err := pc.WriteTo(packet, remote); err != nil {
		return "", 0, false
	}

	buf := make([]byte, 1024)
	for time.Now().Before(deadline) {
		n, _, err := pc.ReadFrom(buf)
		if err != nil {
			return "", 0, false
		}
		if ip, port, ok := parseStunMappedAddress(buf[:n], txID); ok {
			return ip, port, true
		}
	}
	return "", 0, false
}

func buildStunBindingRequest(txID []byte) []byte {
	packet := make([]byte, 20)
	binary.BigEndian.PutUint16(packet[0:2], 0x0001)
	binary.BigEndian.PutUint16(packet[2:4], 0x0000)
	binary.BigEndian.PutUint32(packet[4:8], stunMagicCookie)
	copy(packet[8:20], txID[:min(12, len(txID))])
	return packet
}

func parseStunMappedAddress(data []byte, expectedTxID []byte) (string, uint16, bool) {
	if len(data) < 20 || len(expectedTxID) < 12 {
		return "", 0, false
	}
	if binary.BigEndian.Uint16(data[0:2]) != 0x0101 {
		return "", 0, false
	}
	if binary.BigEndian.Uint32(data[4:8]) != stunMagicCookie {
		return "", 0, false
	}
	if !bytes.Equal(data[8:20], expectedTxID[:12]) {
		return "", 0, false
	}

	msgLen := int(binary.BigEndian.Uint16(data[2:4]))
	end := min(len(data), 20+msgLen)
	offset := 20
	for offset+4 <= end {
		attrType := binary.BigEndian.Uint16(data[offset : offset+2])
		attrLen := int(binary.BigEndian.Uint16(data[offset+2 : offset+4]))
		valueStart := offset + 4
		if valueStart+attrLen > end {
			break
		}
		if (attrType == 0x0020 || attrType == 0x0001) && attrLen >= 8 && data[valueStart+1] == 0x01 {
			rawPort := binary.BigEndian.Uint16(data[valueStart+2 : valueStart+4])
			rawIP := binary.BigEndian.Uint32(data[valueStart+4 : valueStart+8])
			port := rawPort
			ipVal := rawIP
			if attrType == 0x0020 {
				port = rawPort ^ uint16(stunMagicCookie>>16)
				ipVal = rawIP ^ stunMagicCookie
			}
			ip := fmt.Sprintf("%d.%d.%d.%d", byte(ipVal>>24), byte(ipVal>>16), byte(ipVal>>8), byte(ipVal))
			return ip, port, true
		}
		offset = valueStart + ((attrLen + 3) &^ 3)
	}
	return "", 0, false
}

func classifyNatMapping(mapped1, mapped2 string, firstOk, secondOk bool) string {
	if !firstOk {
		return natTypeUdpBlocked
	}
	if !secondOk {
		return natTypeSingleServer
	}
	if mapped1 == mapped2 {
		return natTypeCone
	}
	return natTypeSymmetric
}

// handleProbeAiRisk runs deep AI anti-risk probes through the selected proxy:
//  1. ChatGPT Sentinel PoW difficulty & Turnstile risk check
//  2. Claude trace + real Anthropic API gate check
//  3. Google / YouTube / Gemini "送中" (CN/HK redirect) cross-check
//  4. Developer AI endpoints (OpenAI API, Anthropic API, Cursor)
func handleProbeAiRisk(params *AiRiskProbeParams) *AiRiskProbeResult {
	timeout := timeoutFromMillis(params.Timeout, 8*time.Second)
	ctx, cancel := context.WithTimeout(context.Background(), timeout*3)
	defer cancel()

	env := serviceEnv{
		ctx:       ctx,
		proxyName: params.ProxyName,
		timeout:   timeout,
	}

	var (
		wg         sync.WaitGroup
		chatGptRes ChatGptRiskResult
		claudeRes  ClaudeRiskResult
		ytItem     ServiceCheckItem
		geminiItem ServiceCheckItem
		googleDom  string
		openaiApi  AiDevServiceItem
		cursorApi  AiDevServiceItem
	)

	wg.Add(6)
	go func() {
		defer wg.Done()
		chatGptRes = probeChatGptSentinel(env)
	}()
	go func() {
		defer wg.Done()
		claudeRes = probeClaudeDeep(env)
	}()
	go func() {
		defer wg.Done()
		ytItem = checkYouTubePremium(env)
	}()
	go func() {
		defer wg.Done()
		geminiItem = checkGemini(env)
	}()
	go func() {
		defer wg.Done()
		openaiApi = probeOpenAiApiGate(env)
	}()
	go func() {
		defer wg.Done()
		cursorApi = probeCursorApiGate(env)
		googleDom = probeGoogleLandingHint(env)
	}()
	wg.Wait()

	anthropicDev := AiDevServiceItem{
		ID:         "anthropic-api",
		Status:     claudeRes.Status,
		HttpStatus: claudeRes.HttpStatus,
		Delay:      claudeRes.Delay,
		Detail:     claudeRes.Detail,
	}

	googleRes := evaluateGoogleCnRedirect(
		params.ExitCountry,
		ytItem.Region,
		geminiItem.Region,
		googleDom,
	)

	return &AiRiskProbeResult{
		ChatGpt:     chatGptRes,
		Claude:      claudeRes,
		Google:      googleRes,
		DevServices: []AiDevServiceItem{openaiApi, anthropicDev, cursorApi},
		CheckedAt:   time.Now().UnixMilli(),
	}
}

func randomDeviceUUID() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	h := hex.EncodeToString(b)
	return fmt.Sprintf("%s-%s-%s-%s-%s", h[0:8], h[8:12], h[12:16], h[16:20], h[20:32])
}

type sentinelResponse struct {
	Persona    string `json:"persona"`
	ForceLogin bool   `json:"force_login"`
	Turnstile  struct {
		Required bool `json:"required"`
	} `json:"turnstile"`
	ProofOfWork struct {
		Required   bool   `json:"required"`
		Difficulty string `json:"difficulty"`
	} `json:"proofofwork"`
}

func probeChatGptSentinel(env serviceEnv) ChatGptRiskResult {
	trace := env.get("https://chatgpt.com/cdn-cgi/trace", serviceSmallMaxBody)
	region := ""
	if trace != nil && trace.Error == "" {
		region = normalizeRegion(traceValue(trace.Body, "loc"))
	}

	res := env.send(probeRequest{
		method: http.MethodPost,
		url:    "https://chatgpt.com/backend-anon/sentinel/chat-requirements",
		headers: map[string]string{
			"oai-device-id": randomDeviceUUID(),
			"oai-language":  "en-US",
			"origin":        "https://chatgpt.com",
			"referer":       "https://chatgpt.com/",
			"content-type":  "application/json",
			"accept":        "*/*",
		},
		body:    []byte("{}"),
		maxBody: serviceSmallMaxBody,
	})
	if res == nil || res.Error != "" {
		return ChatGptRiskResult{Status: serviceFailed, Region: region}
	}
	return classifyChatGptSentinel(res.StatusCode, res.Body, region, res.Delay)
}

func classifyChatGptSentinel(statusCode int, body string, region string, delay int64) ChatGptRiskResult {
	out := ChatGptRiskResult{
		Region: region,
		Delay:  delay,
	}
	lower := strings.ToLower(body)
	if strings.Contains(lower, "unsupported_country") ||
		(region != "" && slices.Contains(claudeBlockedRegions, region)) {
		out.Status = serviceUnsupportedRegion
		return out
	}
	if statusCode == http.StatusForbidden {
		if strings.Contains(lower, "just a moment") || strings.Contains(lower, "attention required") || strings.Contains(lower, "blocked") {
			out.Status = serviceBlocked
		} else {
			out.Status = serviceRestricted
		}
		return out
	}
	if statusCode == http.StatusUnauthorized {
		out.Status = "auth-required"
		out.ForceLogin = true
		return out
	}
	if statusCode < 200 || statusCode >= 300 {
		out.Status = statusFromCode(statusCode)
		return out
	}

	var shape map[string]json.RawMessage
	var payload sentinelResponse
	if err := json.Unmarshal([]byte(body), &shape); err != nil ||
		(!bytes.HasPrefix(shape["proofofwork"], []byte("{")) &&
			!bytes.HasPrefix(shape["turnstile"], []byte("{")) &&
			!bytes.Equal(shape["force_login"], []byte("true"))) ||
		json.Unmarshal([]byte(body), &payload) != nil {
		out.Status = serviceFailed
		return out
	}

	out.Persona = payload.Persona
	out.ForceLogin = payload.ForceLogin
	out.TurnstileRequired = payload.Turnstile.Required
	out.PowRequired = payload.ProofOfWork.Required
	out.PowDifficulty = strings.TrimSpace(payload.ProofOfWork.Difficulty)
	out.PowDifficultyRank = rankPowDifficulty(out.PowDifficulty)

	switch {
	case out.PowRequired && out.PowDifficultyRank == 1:
		// Very small hex target (e.g. 000032): extreme PoW -> strong silent-degrade signal.
		out.Status = "degraded"
	case out.PowRequired && out.PowDifficultyRank == 2:
		if out.TurnstileRequired {
			out.Status = "degraded"
		} else {
			out.Status = "elevated"
		}
	case out.ForceLogin:
		out.Status = "auth-required"
	case out.TurnstileRequired:
		out.Status = "elevated"
	case out.PowRequired && out.PowDifficultyRank == 0:
		out.Status = serviceFailed
	default:
		out.Status = "full"
	}
	return out
}

// rankPowDifficulty maps ChatGPT hex target string to trust rank:
//
//	1 = very small hex target (<= 0x0000ff, e.g. 000032) -> high risk / likely degraded
//	2 = small hex target (<= 0x000fff, e.g. 0004f0) -> elevated risk
//	3 = moderate hex target (<= 0x00ffff) -> mild challenge
//	4 = wide hex target (> 0x00ffff, e.g. 06286c, 0fffff) -> clean / full trust
func rankPowDifficulty(difficulty string) int {
	hexStr := strings.TrimPrefix(strings.ToLower(strings.TrimSpace(difficulty)), "0x")
	if hexStr == "" {
		return 0
	}
	val, err := strconv.ParseUint(hexStr, 16, 64)
	if err != nil {
		return 0
	}
	switch {
	case val <= 0x0000ff:
		return 1
	case val <= 0x000fff:
		return 2
	case val <= 0x00ffff:
		return 3
	default:
		return 4
	}
}

func probeClaudeDeep(env serviceEnv) ClaudeRiskResult {
	trace := env.get("https://claude.ai/cdn-cgi/trace", serviceSmallMaxBody)
	region := ""
	if trace != nil && trace.Error == "" {
		region = normalizeRegion(traceValue(trace.Body, "loc"))
	}
	if region != "" && slices.Contains(claudeBlockedRegions, region) {
		return ClaudeRiskResult{
			Status: serviceUnsupportedRegion,
			Region: region,
			Detail: "Unsupported region (" + region + ")",
			Delay:  trace.Delay,
		}
	}

	api := env.send(probeRequest{
		method: http.MethodPost,
		url:    "https://api.anthropic.com/v1/messages",
		headers: map[string]string{
			"anthropic-version": "2023-06-01",
			"content-type":      "application/json",
		},
		body:    []byte("{}"),
		maxBody: serviceSmallMaxBody,
	})
	if api == nil || api.Error != "" {
		return ClaudeRiskResult{Status: serviceFailed, Region: region}
	}
	status := classifyAnthropicApiStatus(api, region)
	detail := fmt.Sprintf("HTTP %d", api.StatusCode)
	if status == serviceAvailable {
		detail = "API gate passed (401 auth expected)"
	} else if status == serviceBlocked {
		detail = "Blocked by Anthropic / WAF"
	} else if status == serviceUnsupportedRegion {
		detail = "Region unsupported"
	}
	return ClaudeRiskResult{
		Status:     status,
		Region:     region,
		HttpStatus: api.StatusCode,
		Detail:     detail,
		Delay:      api.Delay,
	}
}

func classifyAnthropicApiStatus(res *ProbeResult, region string) string {
	if region != "" && slices.Contains(claudeBlockedRegions, region) {
		return serviceUnsupportedRegion
	}
	if res == nil {
		return serviceFailed
	}
	switch res.StatusCode {
	case http.StatusUnauthorized, http.StatusBadRequest:
		// Reaching Anthropic's auth/validation layer proves IP & region were not blocked.
		return serviceAvailable
	case http.StatusForbidden:
		if bodyContains(res, "unsupported", "not available", "region", "country", "territory") {
			return serviceUnsupportedRegion
		}
		return serviceBlocked
	case http.StatusTooManyRequests:
		return serviceRestricted
	case http.StatusUnavailableForLegalReasons:
		return serviceUnsupportedRegion
	default:
		if res.StatusCode >= 200 && res.StatusCode < 300 {
			return serviceAvailable
		}
		return statusFromCode(res.StatusCode)
	}
}

func probeOpenAiApiGate(env serviceEnv) AiDevServiceItem {
	res := env.get("https://api.openai.com/v1/models", serviceSmallMaxBody)
	if res == nil || res.Error != "" {
		st := serviceFailed
		if res != nil && res.Error == probeErrorTimeout {
			st = serviceTimeout
		}
		return AiDevServiceItem{ID: "openai-api", Status: st}
	}
	st := serviceFailed
	detail := fmt.Sprintf("HTTP %d", res.StatusCode)
	switch {
	case res.StatusCode == http.StatusUnauthorized || (res.StatusCode >= 200 && res.StatusCode < 300):
		st = serviceAvailable
		detail = "API gate passed"
	case res.StatusCode == http.StatusForbidden:
		if bodyContains(res, "unsupported_country", "region", "country") {
			st = serviceUnsupportedRegion
			detail = "Unsupported country"
		} else {
			st = serviceBlocked
			detail = "Blocked by OpenAI"
		}
	case res.StatusCode == http.StatusTooManyRequests:
		st = serviceRestricted
		detail = "Rate limited"
	default:
		st = statusFromCode(res.StatusCode)
	}
	return AiDevServiceItem{
		ID:         "openai-api",
		Status:     st,
		HttpStatus: res.StatusCode,
		Delay:      res.Delay,
		Detail:     detail,
	}
}

func probeCursorApiGate(env serviceEnv) AiDevServiceItem {
	res := env.get("https://api2.cursor.sh/", serviceSmallMaxBody)
	if res == nil || res.Error != "" {
		st := serviceFailed
		if res != nil && res.Error == probeErrorTimeout {
			st = serviceTimeout
		}
		return AiDevServiceItem{ID: "cursor", Status: st}
	}
	st := serviceFailed
	detail := fmt.Sprintf("HTTP %d", res.StatusCode)
	switch {
	case res.StatusCode >= 200 && res.StatusCode <= 404:
		if res.StatusCode == http.StatusForbidden {
			st = serviceBlocked
			detail = "Forbidden / WAF"
		} else {
			st = serviceAvailable
			detail = "Gateway reachable"
		}
	case res.StatusCode == http.StatusTooManyRequests:
		st = serviceRestricted
	default:
		st = statusFromCode(res.StatusCode)
	}
	return AiDevServiceItem{
		ID:         "cursor",
		Status:     st,
		HttpStatus: res.StatusCode,
		Delay:      res.Delay,
		Detail:     detail,
	}
}

func probeGoogleLandingHint(env serviceEnv) string {
	res := env.send(probeRequest{
		method:     http.MethodGet,
		url:        "https://www.google.com/",
		noRedirect: true,
		maxBody:    serviceSmallMaxBody,
	})
	if res == nil || res.Error != "" {
		return ""
	}
	if res.header != nil {
		if loc := res.header.Get("Location"); loc != "" {
			return loc
		}
	}
	return res.Url
}

func evaluateGoogleCnRedirect(exitCountry, youtubeRegion, geminiRegion, googleDomain string) GoogleRegionResult {
	exitCC := normalizeRegion(exitCountry)
	ytCC := normalizeRegion(youtubeRegion)
	gemCC := normalizeRegion(geminiRegion)
	domLower := strings.ToLower(googleDomain)

	res := GoogleRegionResult{
		ExitCountry:   exitCC,
		YoutubeRegion: ytCC,
		GeminiRegion:  gemCC,
		GoogleDomain:  googleDomain,
	}

	// Only flag "Google 送中" when exit IP is genuinely outside CN/HK/MO.
	if exitCC == "CN" || exitCC == "HK" || exitCC == "MO" {
		return res
	}

	var reasons []string
	if ytCC == "CN" || ytCC == "HK" {
		reasons = append(reasons, "YouTube="+ytCC)
	}
	if gemCC == "CN" || gemCC == "HK" {
		reasons = append(reasons, "Gemini="+gemCC)
	}
	if strings.Contains(domLower, "google.cn") || strings.Contains(domLower, "google.com.hk") {
		reasons = append(reasons, "Google->CN/HK")
	}

	if len(reasons) > 0 {
		res.RedirectedToCn = true
		res.Detail = strings.Join(reasons, ", ")
	}
	return res
}
