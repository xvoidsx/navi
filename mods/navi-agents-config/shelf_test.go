package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestShelfManifestInRepo(t *testing.T) {
	dir := filepath.Join("..", "..", "wired", "lain", "modelfiles")
	b, err := os.ReadFile(filepath.Join(dir, "shelf.json"))
	if err != nil {
		t.Fatal(err)
	}
	var man shelfManifest
	if err := json.Unmarshal(b, &man); err != nil {
		t.Fatal(err)
	}
	if len(man.Models) == 0 {
		t.Fatal("empty shelf")
	}
	for _, sm := range man.Models {
		if strings.Contains(strings.ToLower(sm.Repo), "qwen4") {
			t.Errorf("Qwen4 must stay off the shelf: %s", sm.Repo)
		}
		if sm.Name == "" || sm.Ollama == "" || sm.Repo == "" || sm.SizeGB <= 0 {
			t.Errorf("incomplete entry: %+v", sm)
		}
		if _, err := os.Stat(filepath.Join(dir, sm.Modelfile)); err != nil {
			t.Errorf("%s: modelfile missing: %v", sm.Name, err)
		}
	}
	// saisei is the default brain and the one GGUF pull
	if man.Models[0].Name != "saisei-abliterated" || man.Models[0].Format != "gguf" {
		t.Errorf("first shelf entry = %+v, want saisei-abliterated gguf", man.Models[0])
	}
}

func TestShelfInstalledNormalization(t *testing.T) {
	sm := shelfModel{Name: "saisei-abliterated", Ollama: "saisei-abliterated:latest"}
	if !shelfInstalled(sm, []ollamaModel{{Name: "saisei-abliterated"}}) {
		t.Error("bare name should match :latest")
	}
	if shelfInstalled(sm, []ollamaModel{{Name: "saisei-abliterated:q8"}}) {
		t.Error("explicit different tag must not match")
	}
}

func TestGenerateModelfileRewritesFrom(t *testing.T) {
	dir := t.TempDir()
	src := filepath.Join(dir, "Modelfile.miko")
	if err := os.WriteFile(src, []byte("# miko\nFROM .\nPARAMETER num_ctx 32768\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	gen, err := generateModelfile(src, "/snap/miko")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(gen, "FROM /snap/miko") || !strings.Contains(gen, "PARAMETER num_ctx 32768") {
		t.Errorf("generated modelfile wrong:\n%s", gen)
	}
	if strings.Contains(gen, "FROM .") {
		t.Error("placeholder FROM survived")
	}
}

func TestSnapshotFilesFilter(t *testing.T) {
	files := snapshotFiles([]hfTreeEntry{
		{Type: "file", Path: ".gitattributes", Size: 10},
		{Type: "file", Path: "assets/logo.png", Size: 10},
		{Type: "directory", Path: "assets", Size: 0},
		{Type: "file", Path: "model.safetensors", Size: 100},
		{Type: "file", Path: "config.json", Size: 5},
	})
	if len(files) != 2 || files[0].Path != "model.safetensors" {
		t.Errorf("snapshot files = %+v", files)
	}
}

func TestEnsureWispModelEntryAdditive(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	dir := filepath.Join(home, ".wisp", "agent")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	existing := `{"providers":{"ollama":{"baseUrl":"http://localhost:11434/v1","api":"openai-completions","apiKey":"ollama","models":[{"id":"saisei-abliterated:latest","name":"mine"}]},"other":{"apiKey":"keep"}}}`
	if err := os.WriteFile(filepath.Join(dir, "models.json"), []byte(existing), 0o644); err != nil {
		t.Fatal(err)
	}
	sm := shelfModel{Name: "miko", Ollama: "miko:latest", ContextWindow: 32768, Reasoning: true}
	if err := ensureWispModelEntry(sm); err != nil {
		t.Fatal(err)
	}
	// second call is a no-op, not a duplicate
	if err := ensureWispModelEntry(sm); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(filepath.Join(dir, "models.json"))
	var doc map[string]any
	if err := json.Unmarshal(b, &doc); err != nil {
		t.Fatal(err)
	}
	providers := doc["providers"].(map[string]any)
	if _, ok := providers["other"]; !ok {
		t.Error("other provider clobbered")
	}
	models := providers["ollama"].(map[string]any)["models"].([]any)
	if len(models) != 2 {
		t.Fatalf("models = %d, want 2 (existing + miko, no dup)", len(models))
	}
	if models[0].(map[string]any)["name"] != "mine" {
		t.Error("existing entry rewritten")
	}
}

func TestConfirmTextSizeGate(t *testing.T) {
	big := shelfModel{Name: "glimmer-1.5-30b", Ollama: "glimmer-1.5-30b:latest", Repo: "xxvoidsxx/Muse-Glimmer-1.5-30B-Uncensored", Format: "safetensors", Quant: "bf16 snapshot", SizeGB: 59.6}
	if !strings.Contains(big.confirmText(), "59.6 GB") || !strings.Contains(big.confirmText(), "lainbox-tier") {
		t.Errorf("big confirm lacks size warning: %s", big.confirmText())
	}
	small := shelfModel{Name: "saisei-abliterated", Ollama: "saisei-abliterated:latest", Repo: "xxvoidsxx/LFM3-1.7B-Heretic-Abliterated-GGUF", Format: "gguf", Quant: "Q4_K_M", SizeGB: 1.1}
	if !strings.Contains(small.confirmText(), "ollama pull hf.co/xxvoidsxx/LFM3-1.7B-Heretic-Abliterated-GGUF:Q4_K_M") {
		t.Errorf("gguf confirm wrong: %s", small.confirmText())
	}
}

// Issue #7: every shelf model is a reasoning model that reasons by
// default in ollama. The manifest must carry the registration that lets
// wisp's thinking-off reach ollama as reasoning_effort:"none".
func TestShelfReasoningRegistration(t *testing.T) {
	dir := filepath.Join("..", "..", "wired", "lain", "modelfiles")
	b, err := os.ReadFile(filepath.Join(dir, "shelf.json"))
	if err != nil {
		t.Fatal(err)
	}
	var man shelfManifest
	if err := json.Unmarshal(b, &man); err != nil {
		t.Fatal(err)
	}
	for _, sm := range man.Models {
		if !sm.Reasoning {
			t.Errorf("%s: reasoning=false, want true (issue #7)", sm.Name)
		}
		if sm.ThinkingLevelMap["off"] != "none" {
			t.Errorf("%s: thinkingLevelMap=%v, want off:none", sm.Name, sm.ThinkingLevelMap)
		}
		if sm.Compat == nil || !sm.Compat.SupportsReasoningEffort {
			t.Errorf("%s: compat=%+v, want supportsReasoningEffort:true", sm.Name, sm.Compat)
		}
	}
}

func TestEnsureWispModelEntryReasoning(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	sm := shelfModel{Name: "saisei-abliterated", Ollama: "saisei-abliterated:latest", Reasoning: true, ContextWindow: 32768}
	if err := ensureWispModelEntry(sm); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(home, ".wisp", "agent", "models.json")
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var doc map[string]any
	if err := json.Unmarshal(b, &doc); err != nil {
		t.Fatal(err)
	}
	models := doc["providers"].(map[string]any)["ollama"].(map[string]any)["models"].([]any)
	entry := models[0].(map[string]any)
	if entry["reasoning"] != true {
		t.Errorf("reasoning=%v, want true", entry["reasoning"])
	}
	if entry["thinkingLevelMap"].(map[string]any)["off"] != "none" {
		t.Errorf("thinkingLevelMap=%v, want off:none", entry["thinkingLevelMap"])
	}
	if entry["compat"].(map[string]any)["supportsReasoningEffort"] != true {
		t.Errorf("compat=%v, want supportsReasoningEffort:true", entry["compat"])
	}
	// Existing entries are never touched, even a wrong one — baseline repairs.
	before := string(b)
	if err := ensureWispModelEntry(sm); err != nil {
		t.Fatal(err)
	}
	b2, _ := os.ReadFile(path)
	if string(b2) != before {
		t.Error("second ensure rewrote models.json")
	}
}
