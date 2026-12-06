package main

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	tea "github.com/charmbracelet/bubbletea"
)

func TestParseWifiDevice(t *testing.T) {
	// Real `nmcli -t -f DEVICE,TYPE device status` shape.
	out := "lo:loopback\neth0:ethernet\nwlan0:wifi\n"
	if got := parseWifiDevice(out); got != "wlan0" {
		t.Fatalf("got %q, want wlan0", got)
	}
	if got := parseWifiDevice("lo:loopback\neth0:ethernet\n"); got != "" {
		t.Fatalf("got %q, want empty (no wifi)", got)
	}
	if got := parseWifiDevice(""); got != "" {
		t.Fatalf("got %q, want empty", got)
	}
}

func TestParseVPNProfiles(t *testing.T) {
	// Real `nmcli -t -f NAME,UUID,TYPE connection show` shape. Note the
	// backslash-escaped colon in the second profile name.
	conns := "HomeWiFi:11111111-2222-3333-4444-555555555555:802-11-wireless\n" +
		"My\\:VPN:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee:wireguard\n" +
		"Wired connection 1:99999999-8888-7777-6666-555555555555:802-3-ethernet\n" +
		"office-wg:cccccccc-dddd-eeee-ffff-000000000000:wireguard\n"
	active := "HomeWiFi\nMy:VPN\n"
	got := parseVPNProfiles(conns, active)
	if len(got) != 2 {
		t.Fatalf("got %d profiles, want 2: %+v", len(got), got)
	}
	if got[0].Name != "My:VPN" || got[0].UUID != "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee" || !got[0].Active {
		t.Fatalf("first profile wrong: %+v", got[0])
	}
	if got[1].Name != "office-wg" || got[1].Active {
		t.Fatalf("second profile wrong: %+v", got[1])
	}
}

func TestParseVPNProfilesNoActive(t *testing.T) {
	conns := "office-wg:cccccccc-dddd-eeee-ffff-000000000000:wireguard\n"
	got := parseVPNProfiles(conns, "")
	if len(got) != 1 || got[0].Active {
		t.Fatalf("expected one inactive profile, got %+v", got)
	}
}

func TestParseHotspotActive(t *testing.T) {
	out := "HomeWiFi:802-11-wireless\nHotspot:802-11-wireless\n"
	if !parseHotspotActive(out) {
		t.Fatal("expected hotspot active")
	}
	if parseHotspotActive("HomeWiFi:802-11-wireless\n") {
		t.Fatal("expected hotspot inactive")
	}
	if parseHotspotActive("") {
		t.Fatal("expected hotspot inactive on empty input")
	}
}

func TestSpeedHistoryRoundTrip(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_DATA_HOME", dir)

	if got := loadSpeedHistory(); len(got) != 0 {
		t.Fatalf("expected empty history, got %d", len(got))
	}
	now := time.Now().Truncate(time.Second)
	appendSpeedHistory(speedEntry{Time: now, PingMs: 23.4, DownMbps: 112.5, UpMbps: 11.2})
	got := loadSpeedHistory()
	if len(got) != 1 {
		t.Fatalf("expected 1 entry, got %d", len(got))
	}
	e := got[0]
	if !e.Time.Equal(now) || e.PingMs != 23.4 || e.DownMbps != 112.5 || e.UpMbps != 11.2 {
		t.Fatalf("entry mismatch: %+v", e)
	}
	// File shape is the documented JSON contract.
	raw, _ := os.ReadFile(filepath.Join(dir, "navi", "navi-networking", "speed-history.json"))
	var decoded []map[string]any
	if err := json.Unmarshal(raw, &decoded); err != nil {
		t.Fatalf("history file is not valid JSON: %v", err)
	}
	for _, k := range []string{"time", "ping_ms", "down_mbps", "up_mbps"} {
		if _, ok := decoded[0][k]; !ok {
			t.Fatalf("history JSON missing key %q", k)
		}
	}
}

func TestSpeedHistoryCap(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_DATA_HOME", dir)
	for i := 0; i < maxSpeedHistory+10; i++ {
		appendSpeedHistory(speedEntry{Time: time.Now(), PingMs: float64(i), DownMbps: float64(i), UpMbps: 1})
	}
	got := loadSpeedHistory()
	if len(got) != maxSpeedHistory {
		t.Fatalf("expected cap of %d, got %d", maxSpeedHistory, len(got))
	}
	// Oldest entries dropped first.
	if got[0].PingMs != 10 {
		t.Fatalf("expected oldest kept entry to be #10, got ping %v", got[0].PingMs)
	}
}

func TestSpeedHistoryCorruptReadsEmpty(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_DATA_HOME", dir)
	p := filepath.Join(dir, "navi", "navi-networking")
	os.MkdirAll(p, 0o755)
	os.WriteFile(filepath.Join(p, "speed-history.json"), []byte("{nope"), 0o644)
	if got := loadSpeedHistory(); len(got) != 0 {
		t.Fatalf("corrupt file should read as empty, got %d", len(got))
	}
	// Appending over a corrupt file heals it.
	appendSpeedHistory(speedEntry{Time: time.Now(), PingMs: 1, DownMbps: 2, UpMbps: 3})
	if got := loadSpeedHistory(); len(got) != 1 {
		t.Fatalf("expected healed history to have 1 entry, got %d", len(got))
	}
}

func TestClearSpeedHistory(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_DATA_HOME", dir)
	appendSpeedHistory(speedEntry{Time: time.Now(), PingMs: 1, DownMbps: 2, UpMbps: 3})
	clearSpeedHistory()
	if got := loadSpeedHistory(); len(got) != 0 {
		t.Fatalf("expected empty history after clear, got %d", len(got))
	}
}

func TestHotspotQR(t *testing.T) {
	// The QR payload guests scan must be the standard WIFI: format.
	got := wifiQR("navi-cloudbook", "WPA2", "wired-drop-01")
	want := "WIFI:T:WPA;S:navi-cloudbook;P:wired-drop-01;;"
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
	// Secrets with QR-hostile characters stay escaped.
	got = wifiQR("my;ssid", "WPA2", "p:a,ss")
	if !strings.Contains(got, `S:my\;ssid`) || !strings.Contains(got, `P:p\:a\,ss`) {
		t.Fatalf("escaping broken: %q", got)
	}
}

func TestGenHotspotPassword(t *testing.T) {
	pw := genHotspotPassword()
	if len(pw) != 12 {
		t.Fatalf("expected 12-char password, got %q", pw)
	}
	// Unambiguous alphabet only: no 0/O/1/l/I.
	for _, r := range pw {
		if strings.ContainsRune("0O1lI", r) {
			t.Fatalf("ambiguous char %q in %q", r, pw)
		}
	}
	if genHotspotPassword() == pw {
		t.Fatal("two generated passwords should not collide (astronomically unlikely)")
	}
}

func TestDefaultHotspotSSID(t *testing.T) {
	// Must always return something usable, even without a hostname.
	if got := defaultHotspotSSID(); got == "" {
		t.Fatal("SSID default must not be empty")
	}
}

func keyMsgFor(s string) tea.KeyMsg {
	switch s {
	case "up":
		return tea.KeyMsg{Type: tea.KeyUp}
	case "down":
		return tea.KeyMsg{Type: tea.KeyDown}
	case "tab":
		return tea.KeyMsg{Type: tea.KeyTab}
	case "enter":
		return tea.KeyMsg{Type: tea.KeyEnter}
	case "esc":
		return tea.KeyMsg{Type: tea.KeyEsc}
	case "backspace":
		return tea.KeyMsg{Type: tea.KeyBackspace}
	case "ctrl+r":
		return tea.KeyMsg{Type: tea.KeyCtrlR}
	default:
		return tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune(s)}
	}
}

func TestHotspotFieldEditing(t *testing.T) {
	m := initialModel()
	m.wifiDev = "wlan0"
	nm, _ := m.openExtra(screenHotspot)
	m = nm.(model)
	if m.screen != screenHotspot {
		t.Fatalf("expected hotspot screen, got %v", m.screen)
	}
	if m.hotspotSSID == "" || m.hotspotPW == "" {
		t.Fatal("expected defaulted SSID and generated password")
	}
	// Type into the SSID field (cursor 0).
	m.hotspotSSID = ""
	nm, _ = m.updateHotspot(keyMsgFor("a"))
	m = nm.(model)
	nm, _ = m.updateHotspot(keyMsgFor("b"))
	m = nm.(model)
	if m.hotspotSSID != "ab" {
		t.Fatalf("expected SSID %q, got %q", "ab", m.hotspotSSID)
	}
	// Up at field 0 must stay at 0 (no wraparound).
	nm, _ = m.updateHotspot(keyMsgFor("up"))
	m = nm.(model)
	if m.hotspotCursor != 0 {
		t.Fatalf("up at field 0 moved cursor to %d", m.hotspotCursor)
	}
	// Down then up moves between fields.
	nm, _ = m.updateHotspot(keyMsgFor("down"))
	m = nm.(model)
	if m.hotspotCursor != 1 {
		t.Fatalf("down did not move to password field: %d", m.hotspotCursor)
	}
	nm, _ = m.updateHotspot(keyMsgFor("up"))
	m = nm.(model)
	if m.hotspotCursor != 0 {
		t.Fatalf("up did not return to SSID field: %d", m.hotspotCursor)
	}
	// Backspace edits the focused field.
	nm, _ = m.updateHotspot(keyMsgFor("backspace"))
	m = nm.(model)
	if m.hotspotSSID != "a" {
		t.Fatalf("expected SSID %q after backspace, got %q", "a", m.hotspotSSID)
	}
	// Letters that look like hotkeys still type.
	nm, _ = m.updateHotspot(keyMsgFor("x"))
	m = nm.(model)
	if m.hotspotSSID != "ax" {
		t.Fatalf("expected %q, got %q", "ax", m.hotspotSSID)
	}
	// Short password refuses to start.
	m.hotspotPW = "short"
	m.info = ConnectionInfo{}
	nm, _ = m.updateHotspot(keyMsgFor("enter"))
	m = nm.(model)
	if m.err == nil || !strings.Contains(m.err.Error(), "8 characters") {
		t.Fatalf("expected password-length error, got %v", m.err)
	}
	// ctrl+r regenerates the password.
	nm, _ = m.updateHotspot(keyMsgFor("ctrl+r"))
	m = nm.(model)
	if len(m.hotspotPW) != 12 {
		t.Fatalf("expected regenerated 12-char password, got %q", m.hotspotPW)
	}
}

func TestHotspotConfirmWhenClientConnected(t *testing.T) {
	m := initialModel()
	m.wifiDev = "wlan0"
	nm, _ := m.openExtra(screenHotspot)
	m = nm.(model)
	m.hotspotSSID = "test-ap"
	m.hotspotPW = "longenoughpw"
	m.info = ConnectionInfo{SSID: "HomeWiFi", Device: "wlan0"}
	m.loading = false // startup scan has settled by the time a user opens this
	nm, _ = m.updateHotspot(keyMsgFor("enter"))
	m = nm.(model)
	if !m.hotspotConfirm {
		t.Fatal("expected disconnect-confirm when wifi is joined as a client")
	}
	if m.loading {
		t.Fatal("should not start loading before confirm")
	}
	nm, _ = m.updateHotspot(keyMsgFor("esc"))
	m = nm.(model)
	if m.hotspotConfirm {
		t.Fatal("esc should cancel the confirm")
	}
}

func TestVPNKeys(t *testing.T) {
	m := initialModel()
	m.vpnProfiles = []vpnProfile{{Name: "a", UUID: "u1"}, {Name: "b", UUID: "u2"}}
	m.screen = screenVPN
	// Cursor movement.
	nm, _ := m.updateVPN(keyMsgFor("down"))
	m = nm.(model)
	if m.vpnCursor != 1 {
		t.Fatalf("expected cursor 1, got %d", m.vpnCursor)
	}
	nm, _ = m.updateVPN(keyMsgFor("up"))
	m = nm.(model)
	if m.vpnCursor != 0 {
		t.Fatalf("expected cursor 0, got %d", m.vpnCursor)
	}
	// Import mode.
	nm, _ = m.updateVPN(keyMsgFor("i"))
	m = nm.(model)
	if !m.vpnImporting {
		t.Fatal("expected import mode")
	}
	nm, _ = m.updateVPN(keyMsgFor("~"))
	m = nm.(model)
	if !strings.HasPrefix(m.vpnImportPath, "~") {
		t.Fatalf("expected typed path, got %q", m.vpnImportPath)
	}
	nm, _ = m.updateVPN(keyMsgFor("esc"))
	m = nm.(model)
	if m.vpnImporting {
		t.Fatal("esc should leave import mode")
	}
}

func TestOpenExtraHotspotNoWifi(t *testing.T) {
	m := initialModel()
	m.wifiDev = ""
	nm, _ := m.openExtra(screenHotspot)
	m = nm.(model)
	if m.screen == screenHotspot {
		t.Fatal("hotspot screen must not open without a wifi device")
	}
	if m.err == nil {
		t.Fatal("expected an error explaining the missing wifi device")
	}
}

func TestHistoryClearFlow(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_DATA_HOME", dir)
	m := initialModel()
	nm, _ := m.openExtra(screenSpeedHistory)
	m = nm.(model)
	appendSpeedHistory(speedEntry{Time: time.Now(), PingMs: 1, DownMbps: 2, UpMbps: 3})
	m.history = loadSpeedHistory()
	// x arms the confirm.
	nm, _ = m.updateHistory(keyMsgFor("x"))
	m = nm.(model)
	if !m.historyConfirmClear {
		t.Fatal("expected clear confirm to arm")
	}
	// esc backs out.
	nm, _ = m.updateHistory(keyMsgFor("esc"))
	m = nm.(model)
	if m.historyConfirmClear {
		t.Fatal("esc should disarm the confirm")
	}
	// x then enter clears.
	nm, _ = m.updateHistory(keyMsgFor("x"))
	m = nm.(model)
	nm, _ = m.updateHistory(keyMsgFor("enter"))
	m = nm.(model)
	if len(m.history) != 0 || m.historyConfirmClear {
		t.Fatalf("expected cleared history, got %+v", m.history)
	}
	if got := loadSpeedHistory(); len(got) != 0 {
		t.Fatal("expected history file gone after clear")
	}
}

func TestIsBrokenProfileError(t *testing.T) {
	cases := []struct {
		name string
		err  error
		want bool
	}{
		{"full nmcli line", errors.New("Error: Connection activation failed: 802-11-wireless-security.key-mgmt: property is missing"), true},
		{"bare property text", errors.New("802-11-wireless-security.key-mgmt: property is missing"), true},
		{"nil", nil, false},
		{"empty", errors.New(""), false},
		{"wrong password", errors.New("Error: Connection activation failed: Secrets were required, but not provided"), false},
		{"timeout", errors.New("Error: Connection activation failed: Connection timeout"), false},
		{"no such network", errors.New("Error: No network with SSID 'HerWifi' found"), false},
		{"other property missing", errors.New("Error: Connection activation failed: 802-11-wireless-security.psk: property is missing"), false},
		{"key-mgmt without the section", errors.New("key-mgmt: property is missing"), false},
	}
	for _, tc := range cases {
		if got := isBrokenProfileError(tc.err); got != tc.want {
			t.Fatalf("%s: got %v, want %v (err %v)", tc.name, got, tc.want, tc.err)
		}
	}
}

// fakeNmcli installs a stub nmcli on PATH that logs every invocation to
// $NMCLI_FAKE_LOG and behaves per script. It returns the call-log path.
func fakeNmcli(t *testing.T, script string) string {
	t.Helper()
	dir := t.TempDir()
	p := filepath.Join(dir, "nmcli")
	if err := os.WriteFile(p, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	log := filepath.Join(dir, "calls.log")
	t.Setenv("NMCLI_FAKE_LOG", log)
	t.Setenv("NMCLI_FAKE_COUNT", filepath.Join(dir, "count"))
	return log
}

func readCalls(t *testing.T, log string) []string {
	t.Helper()
	raw, err := os.ReadFile(log)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		t.Fatal(err)
	}
	trimmed := strings.TrimSpace(string(raw))
	if trimmed == "" {
		return nil
	}
	return strings.Split(trimmed, "\n")
}

func TestConnectNetworkRepairsBrokenProfile(t *testing.T) {
	// First connect fails with the broken-profile error; everything else
	// succeeds. Real nmcli stderr shape for the failure.
	log := fakeNmcli(t, `#!/bin/sh
count_file="$NMCLI_FAKE_COUNT"
n=$(cat "$count_file" 2>/dev/null || echo 0)
n=$((n + 1))
printf '%s' "$n" > "$count_file"
printf '%s\n' "$*" >> "$NMCLI_FAKE_LOG"
case "$*" in
  "device wifi connect "*)
    if [ "$n" -eq 1 ]; then
      printf '%s\n' "Error: Connection activation failed: 802-11-wireless-security.key-mgmt: property is missing" >&2
      exit 1
    fi
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
`)
	if err := connectNetwork(context.Background(), Network{SSID: "HerWifi"}, "test-password"); err != nil {
		t.Fatalf("expected repair + retry to succeed, got %v", err)
	}
	calls := readCalls(t, log)
	want := []string{
		"device wifi connect HerWifi password test-password",
		"connection delete HerWifi",
		"device wifi connect HerWifi password test-password",
	}
	if len(calls) != len(want) {
		t.Fatalf("got %d nmcli calls %v, want %d: %v", len(calls), calls, len(want), want)
	}
	for i, w := range want {
		if calls[i] != w {
			t.Fatalf("call %d: got %q, want %q", i, calls[i], w)
		}
	}
}

func TestConnectNetworkWrongPasswordDeletesNothing(t *testing.T) {
	log := fakeNmcli(t, `#!/bin/sh
printf '%s\n' "$*" >> "$NMCLI_FAKE_LOG"
case "$*" in
  "device wifi connect "*)
    printf '%s\n' "Error: Connection activation failed: Secrets were required, but not provided" >&2
    exit 1
    ;;
  *)
    exit 0
    ;;
esac
`)
	err := connectNetwork(context.Background(), Network{SSID: "HerWifi"}, "wrong-password")
	if err == nil || !strings.Contains(err.Error(), "Secrets were required") {
		t.Fatalf("expected the secrets error, got %v", err)
	}
	calls := readCalls(t, log)
	if len(calls) != 1 || calls[0] != "device wifi connect HerWifi password wrong-password" {
		t.Fatalf("expected exactly one connect and no delete, got %v", calls)
	}
}

func TestConnectNetworkRetryFailureSurfacesRetryError(t *testing.T) {
	// Every connect fails with the broken-profile error: the repair must
	// retry exactly once (3 calls total), not loop, and surface the
	// retry's error.
	log := fakeNmcli(t, `#!/bin/sh
printf '%s\n' "$*" >> "$NMCLI_FAKE_LOG"
case "$*" in
  "device wifi connect "*)
    printf '%s\n' "Error: Connection activation failed: 802-11-wireless-security.key-mgmt: property is missing" >&2
    exit 1
    ;;
  *)
    exit 0
    ;;
esac
`)
	err := connectNetwork(context.Background(), Network{SSID: "HerWifi"}, "test-password")
	if err == nil || !isBrokenProfileError(err) {
		t.Fatalf("expected the retry's key-mgmt error, got %v", err)
	}
	calls := readCalls(t, log)
	if len(calls) != 3 {
		t.Fatalf("expected exactly 3 calls (connect, delete, connect), got %v", calls)
	}
}
