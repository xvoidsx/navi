package main

// The xvoidsx model shelf: wired/lain/modelfiles/shelf.json lists the
// models mirrored under xxvoidsxx on Hugging Face, one Modelfile beside
// each entry. The agent center reads the manifest, shows what is already
// in ollama, and downloads the rest in place:
//
//   gguf entries        ollama pull hf.co/<repo>:<quant>, then
//                       ollama create <name> -f <Modelfile>
//   safetensors entries snapshot-download the repo from HF, rewrite the
//                       Modelfile FROM to the snapshot dir, then
//                       ollama create <name> -f <generated Modelfile>
//
// Safetensors import only works for architectures ollama supports; when
// create refuses, the snapshot stays on disk (path printed) so it can be
// converted to GGUF instead of re-downloaded. Qwen4 is deliberately not
// on this shelf (Raven, 2026-12-30 — focus stays on smaller models).

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"
)

type shelfModel struct {
	Name             string            `json:"name"`
	Ollama           string            `json:"ollama"`
	Repo             string            `json:"repo"`
	Format           string            `json:"format"` // gguf | safetensors
	Quant            string            `json:"quant"`
	SizeGB           float64           `json:"sizeGB"`
	Modelfile        string            `json:"modelfile"`
	Description      string            `json:"description"`
	ContextWindow    int               `json:"contextWindow"`
	Reasoning        bool              `json:"reasoning"`
	ThinkingLevelMap map[string]string `json:"thinkingLevelMap,omitempty"`
	Compat           *shelfCompat      `json:"compat,omitempty"`
}

type shelfCompat struct {
	SupportsReasoningEffort bool `json:"supportsReasoningEffort"`
}

type shelfManifest struct {
	Models []shelfModel `json:"models"`
}

// shelfDir finds the deployed manifest directory. navi deploys wired/ to
// /usr/share/navi/wired, so the shelf rides along; the relative paths are
// for running the mod from a navi checkout.
func shelfDir() string {
	if d := os.Getenv("NAVI_SHELF_DIR"); d != "" {
		return d
	}
	home, _ := os.UserHomeDir()
	cands := []string{
		"/usr/share/navi/wired/lain/modelfiles",
		filepath.Join(home, ".local", "share", "navi", "lain", "modelfiles"),
		"wired/lain/modelfiles",
		"../../wired/lain/modelfiles",
	}
	for _, c := range cands {
		if _, err := os.Stat(filepath.Join(c, "shelf.json")); err == nil {
			return c
		}
	}
	return ""
}

func loadShelf() ([]shelfModel, string, string) {
	dir := shelfDir()
	if dir == "" {
		return nil, "", "shelf manifest not found — navi-update deploys it to /usr/share/navi/wired/lain/modelfiles"
	}
	b, err := os.ReadFile(filepath.Join(dir, "shelf.json"))
	if err != nil {
		return nil, dir, "couldn't read shelf.json: " + firstLine(err.Error())
	}
	var man shelfManifest
	if err := json.Unmarshal(b, &man); err != nil {
		return nil, dir, "shelf.json is malformed: " + firstLine(err.Error())
	}
	return man.Models, dir, ""
}

// normalizeOllamaName makes "saisei-abliterated" and
// "saisei-abliterated:latest" compare equal; explicit tags stay distinct.
func normalizeOllamaName(n string) string {
	n = strings.TrimSpace(n)
	if !strings.Contains(n, ":") {
		return n + ":latest"
	}
	return n
}

func shelfInstalled(sm shelfModel, installed []ollamaModel) bool {
	want := normalizeOllamaName(sm.Ollama)
	for _, om := range installed {
		if normalizeOllamaName(om.Name) == want {
			return true
		}
	}
	return false
}

// sizeGate: big downloads get an explicit warning in the confirm line.
func (sm shelfModel) sizeWarning() string {
	switch {
	case sm.SizeGB >= 30:
		return " — lainbox-tier download, make sure the disk and the afternoon can take it"
	case sm.SizeGB >= 8:
		return " — a real download; snapshot + ollama copy both live on disk"
	default:
		return ""
	}
}

func (sm shelfModel) confirmText() string {
	how := "ollama pull hf.co/" + sm.Repo + ":" + sm.Quant + " + create " + sm.Ollama
	if sm.Format != "gguf" {
		how = "HF snapshot of " + sm.Repo + " + ollama create " + sm.Ollama
	}
	return fmt.Sprintf("download %s (%.1f GB, %s)? %s%s — enter again to go, esc to back out",
		sm.Name, sm.SizeGB, sm.Quant, how, sm.sizeWarning())
}

type shelfDoneMsg struct {
	err  error
	name string
}

// downloadShelfCmd runs with the real terminal attached so ollama pull
// progress and snapshot progress are visible, same dance as pullModelCmd.
func downloadShelfCmd(sm shelfModel, dir string) tea.Cmd {
	return func() tea.Msg {
		if prog != nil {
			_ = prog.ReleaseTerminal()
			defer func() { _ = prog.RestoreTerminal() }()
		}
		fmt.Printf("\nnavi shelf: %s (%.1f GB) from %s\n\n", sm.Name, sm.SizeGB, sm.Repo)
		err := downloadShelf(sm, dir, os.Stdout)
		if err != nil {
			fmt.Println("\nfailed:", err)
		} else {
			fmt.Println("\n" + sm.Ollama + " is installed — enter on it launches wisp.")
		}
		fmt.Print("\npress enter to return to the agent center…")
		buf := make([]byte, 1)
		_, _ = os.Stdin.Read(buf)
		return shelfDoneMsg{err: err, name: sm.Name}
	}
}

func downloadShelf(sm shelfModel, dir string, log io.Writer) error {
	modelfile := filepath.Join(dir, sm.Modelfile)
	if sm.Format == "gguf" {
		if err := runStreaming(log, "ollama", "pull", "hf.co/"+sm.Repo+":"+sm.Quant); err != nil {
			return fmt.Errorf("ollama pull: %w", err)
		}
		if err := runStreaming(log, "ollama", "create", sm.Ollama, "-f", modelfile); err != nil {
			return fmt.Errorf("ollama create: %w", err)
		}
		return nil
	}
	// safetensors: snapshot, then create from a generated Modelfile.
	home, _ := os.UserHomeDir()
	snap := filepath.Join(home, ".cache", "navi", "shelf", sm.Name)
	if err := downloadSnapshot(sm.Repo, snap, log); err != nil {
		return err
	}
	gen, err := generateModelfile(modelfile, snap)
	if err != nil {
		return err
	}
	genPath := filepath.Join(snap, "Modelfile.navi")
	if err := os.WriteFile(genPath, []byte(gen), 0o644); err != nil {
		return err
	}
	if err := runStreaming(log, "ollama", "create", sm.Ollama, "-f", genPath); err != nil {
		return fmt.Errorf("ollama create refused (architecture may need a GGUF conversion) — snapshot kept at %s: %w", snap, err)
	}
	return nil
}

func runStreaming(log io.Writer, name string, args ...string) error {
	fmt.Fprintf(log, "$ %s %s\n", name, strings.Join(args, " "))
	cmd := exec.Command(name, args...)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
	return cmd.Run()
}

// generateModelfile rewrites the FROM line of a shelf Modelfile to point
// at the downloaded snapshot, keeping every PARAMETER.
func generateModelfile(srcPath, snapshotDir string) (string, error) {
	b, err := os.ReadFile(srcPath)
	if err != nil {
		return "", fmt.Errorf("reading %s: %w", srcPath, err)
	}
	var out []string
	replaced := false
	for _, line := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(strings.TrimSpace(line), "FROM ") {
			out = append(out, "FROM "+snapshotDir)
			replaced = true
			continue
		}
		out = append(out, line)
	}
	if !replaced {
		out = append([]string{"FROM " + snapshotDir}, out...)
	}
	return strings.Join(out, "\n"), nil
}

// --- Hugging Face snapshot download (stdlib only) ---

type hfTreeEntry struct {
	Type string `json:"type"`
	Path string `json:"path"`
	Size int64  `json:"size"`
}

// snapshotFiles picks what an ollama safetensors import needs and drops
// repo furniture (assets, eval results, gitattributes).
func snapshotFiles(entries []hfTreeEntry) []hfTreeEntry {
	var out []hfTreeEntry
	for _, e := range entries {
		if e.Type != "file" {
			continue
		}
		if e.Path == ".gitattributes" || strings.HasPrefix(e.Path, "assets/") ||
			strings.HasPrefix(e.Path, ".eval_results/") {
			continue
		}
		out = append(out, e)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Size > out[j].Size })
	return out
}

func downloadSnapshot(repo, dest string, log io.Writer) error {
	client := &http.Client{Timeout: 0}
	treeURL := "https://huggingface.co/api/models/" + repo + "/tree/main?recursive=true"
	resp, err := client.Get(treeURL)
	if err != nil {
		return fmt.Errorf("listing %s: %w", repo, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return fmt.Errorf("listing %s: HTTP %d", repo, resp.StatusCode)
	}
	var entries []hfTreeEntry
	if err := json.NewDecoder(resp.Body).Decode(&entries); err != nil {
		return fmt.Errorf("parsing HF tree: %w", err)
	}
	files := snapshotFiles(entries)
	if len(files) == 0 {
		return fmt.Errorf("%s has no downloadable files", repo)
	}
	var total int64
	for _, f := range files {
		total += f.Size
	}
	fmt.Fprintf(log, "snapshot: %d files, %.1f GB -> %s\n", len(files), float64(total)/1e9, dest)
	var done int64
	for _, f := range files {
		target := filepath.Join(dest, filepath.FromSlash(f.Path))
		if fi, err := os.Stat(target); err == nil && fi.Size() == f.Size {
			done += f.Size
			fmt.Fprintf(log, "  have %s\n", f.Path)
			continue
		}
		if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
			return err
		}
		u := "https://huggingface.co/" + repo + "/resolve/main/" +
			strings.Join(escapePathSegments(f.Path), "/")
		if err := downloadFile(client, u, target, f, &done, total, log); err != nil {
			return err
		}
	}
	return nil
}

func escapePathSegments(p string) []string {
	parts := strings.Split(p, "/")
	for i := range parts {
		parts[i] = url.PathEscape(parts[i])
	}
	return parts
}

func downloadFile(client *http.Client, u, target string, f hfTreeEntry, done *int64, total int64, log io.Writer) error {
	resp, err := client.Get(u)
	if err != nil {
		return fmt.Errorf("downloading %s: %w", f.Path, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return fmt.Errorf("downloading %s: HTTP %d", f.Path, resp.StatusCode)
	}
	tmp := target + ".part"
	out, err := os.Create(tmp)
	if err != nil {
		return err
	}
	buf := make([]byte, 1<<20)
	var written int64
	lastPct := -1
	start := time.Now()
	for {
		n, rerr := resp.Body.Read(buf)
		if n > 0 {
			if _, werr := out.Write(buf[:n]); werr != nil {
				out.Close()
				return werr
			}
			written += int64(n)
			if total > 0 {
				pct := int((*done + written) * 100 / total)
				if pct != lastPct && pct%2 == 0 {
					lastPct = pct
					mbps := float64(written) / 1e6 / maxFloat(time.Since(start).Seconds(), 0.1)
					fmt.Fprintf(log, "\r  %s — %d%% of snapshot (%.0f MB/s)   ", f.Path, pct, mbps)
				}
			}
		}
		if rerr == io.EOF {
			break
		}
		if rerr != nil {
			out.Close()
			return fmt.Errorf("downloading %s: %w", f.Path, rerr)
		}
	}
	if err := out.Close(); err != nil {
		return err
	}
	if f.Size > 0 && written != f.Size {
		return fmt.Errorf("%s: got %d bytes, expected %d — re-run to resume", f.Path, written, f.Size)
	}
	if err := os.Rename(tmp, target); err != nil {
		return err
	}
	*done += written
	fmt.Fprintf(log, "\r  %s — done (%.1f GB)                    \n", f.Path, float64(written)/1e9)
	return nil
}

func maxFloat(a, b float64) float64 {
	if a > b {
		return a
	}
	return b
}

// --- wisp launch ---

// ensureWispModelEntry adds the model to ~/.wisp/agent/models.json if it
// is not already listed, preserving every other provider/model. Existing
// entries are never touched (customized configs are sacred) — repairing a
// wrong registration in an existing entry is navi-baseline's job (issue #7).
// Reasoning entries carry thinkingLevelMap off->"none" and
// compat.supportsReasoningEffort so wisp's thinking-off default reaches
// ollama as reasoning_effort:"none"; without them the model reasons by
// default and every answer pays for a hidden reasoning pass (issue #7).
func ensureWispModelEntry(sm shelfModel) error {
	home, _ := os.UserHomeDir()
	dir := filepath.Join(home, ".wisp", "agent")
	path := filepath.Join(dir, "models.json")
	doc := map[string]any{}
	if b, err := os.ReadFile(path); err == nil {
		_ = json.Unmarshal(b, &doc)
	}
	providers, _ := doc["providers"].(map[string]any)
	if providers == nil {
		providers = map[string]any{}
		doc["providers"] = providers
	}
	ollama, _ := providers["ollama"].(map[string]any)
	if ollama == nil {
		ollama = map[string]any{
			"baseUrl": "http://localhost:11434/v1",
			"api":     "openai-completions",
			"apiKey":  "ollama",
		}
		providers["ollama"] = ollama
	}
	models, _ := ollama["models"].([]any)
	for _, m := range models {
		if mm, ok := m.(map[string]any); ok && mm["id"] == sm.Ollama {
			return nil // already listed; leave the user's file alone
		}
	}
	ctx := sm.ContextWindow
	if ctx == 0 {
		ctx = 32768
	}
	entry := map[string]any{
		"id":            sm.Ollama,
		"name":          sm.Name + " (local)",
		"reasoning":     sm.Reasoning,
		"input":         []string{"text"},
		"contextWindow": ctx,
		"maxTokens":     4096,
		"cost":          map[string]any{"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0},
	}
	if sm.Reasoning {
		// Manifest carries the map/compat; synthesize the canonical
		// shape for an older manifest that predates issue #7.
		tlm := sm.ThinkingLevelMap
		if tlm["off"] == "" {
			tlm = map[string]string{"off": "none"}
		}
		entry["thinkingLevelMap"] = tlm
		supports := true
		if sm.Compat != nil {
			supports = sm.Compat.SupportsReasoningEffort
		}
		entry["compat"] = map[string]any{"supportsReasoningEffort": supports}
	}
	ollama["models"] = append(models, entry)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	b, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(b, '\n'), 0o644)
}

func wispBinary() string {
	if p, err := exec.LookPath("wisp"); err == nil {
		return p
	}
	home, _ := os.UserHomeDir()
	for _, cand := range []string{
		filepath.Join(home, ".local", "bin", "wisp"),
		filepath.Join(home, ".wisp", "bin", "wisp"),
	} {
		if _, err := os.Stat(cand); err == nil {
			return cand
		}
	}
	return ""
}
