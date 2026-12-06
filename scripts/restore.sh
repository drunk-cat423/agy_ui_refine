#!/usr/bin/env bash
set -euo pipefail

SKIP_PLUGIN_INSTALL=0
DRY_RUN=0
POWERTOOLS_VERSION="latest"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-plugin-install)
      SKIP_PLUGIN_INSTALL=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --powertools-version)
      POWERTOOLS_VERSION="${2:-latest}"
      shift 2
      ;;
    -h|--help)
      cat <<'EOF'
Usage: ./scripts/restore.sh [--skip-plugin-install] [--dry-run] [--powertools-version <tag|latest>]
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIGS_DIR="$REPO_ROOT/configs"

MANIFEST_PATH="$CONFIGS_DIR/plugins-manifest.json"
AGY_UI_PATCH="$CONFIGS_DIR/agy-ui-settings.json"
POWERTOOLS_PATCH="$CONFIGS_DIR/powertools-settings.json"
CUSTOM_CSS_SRC="$CONFIGS_DIR/custom.css"

AGY_CONFIG_TARGET="$HOME/.gemini/config/config.json"
POWERTOOLS_RECEIPT="$HOME/.gemini/config/plugins/agy-powertools/.agy-install.json"
POWERTOOLS_DATA_DIR="$HOME/.gemini/antigravity/plugin_data/agy-powertools"
POWERTOOLS_SETTINGS_TARGET="$POWERTOOLS_DATA_DIR/settings.json"
CUSTOM_CSS_TARGET="$POWERTOOLS_DATA_DIR/custom.css"

BACKUP_STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUPS=()

for f in "$MANIFEST_PATH" "$AGY_UI_PATCH" "$POWERTOOLS_PATCH" "$CUSTOM_CSS_SRC"; do
  if [[ ! -f "$f" ]]; then
    echo "Missing required file: $f" >&2
    exit 1
  fi
done

backup_if_exists() {
  local target="$1"
  if [[ -f "$target" ]]; then
    local backup="${target}.bak.${BACKUP_STAMP}"
    cp -f "$target" "$backup"
    BACKUPS+=("$backup")
    echo "[Backup] $target -> $backup"
  fi
}

merge_json_file() {
  local target="$1"
  local patch="$2"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[DryRun] Would deep-merge $patch -> $target"
    return 0
  fi

  mkdir -p "$(dirname "$target")"
  backup_if_exists "$target"

  if command -v node >/dev/null 2>&1; then
    node - "$target" "$patch" <<'NODE'
const fs = require('node:fs');
const [targetPath, patchPath] = process.argv.slice(2);
const isPlainObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const deepMerge = (base, patch) => {
  const out = { ...base };
  for (const [k, v] of Object.entries(patch)) {
    if (isPlainObject(out[k]) && isPlainObject(v)) {
      out[k] = deepMerge(out[k], v);
    } else {
      out[k] = v;
    }
  }
  return out;
};
let base = {};
if (fs.existsSync(targetPath)) {
  const raw = fs.readFileSync(targetPath, 'utf8').trim();
  if (raw) base = JSON.parse(raw);
}
const patch = JSON.parse(fs.readFileSync(patchPath, 'utf8'));
const merged = deepMerge(base, patch);
fs.writeFileSync(targetPath, JSON.stringify(merged, null, 2) + '\n', 'utf8');
NODE
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$target" "$patch" <<'PY'
import json, os, sys
target_path, patch_path = sys.argv[1], sys.argv[2]
def deep_merge(base, patch):
    out = dict(base)
    for k, v in patch.items():
        if isinstance(out.get(k), dict) and isinstance(v, dict):
            out[k] = deep_merge(out[k], v)
        else:
            out[k] = v
    return out
base = {}
if os.path.exists(target_path):
    with open(target_path, 'r', encoding='utf-8') as f:
        raw = f.read().strip()
        if raw:
            base = json.loads(raw)
with open(patch_path, 'r', encoding='utf-8') as f:
    patch = json.load(f)
merged = deep_merge(base, patch)
with open(target_path, 'w', encoding='utf-8') as f:
    json.dump(merged, f, indent=2, ensure_ascii=False)
    f.write('\n')
PY
  else
    echo "Neither node nor python3 was found to deep-merge JSON safely." >&2
    exit 1
  fi

  echo "[OK] Merged settings -> $target"
}

resolve_powertools_url() {
  local fallback="https://github.com/WhiteBr1ck/agy-powertools/releases/download/v2.19.19/agy-powertools-v2.19.19.zip"
  local api_url
  if [[ "$POWERTOOLS_VERSION" == "latest" ]]; then
    api_url="https://api.github.com/repos/WhiteBr1ck/agy-powertools/releases/latest"
  else
    local tag="v${POWERTOOLS_VERSION#v}"
    api_url="https://api.github.com/repos/WhiteBr1ck/agy-powertools/releases/tags/$tag"
  fi

  local resolved=""
  if command -v curl >/dev/null 2>&1; then
    local json=""
    if json="$(curl -fsSL -H 'User-Agent: agy-ui-refine-restore' "$api_url" 2>/dev/null)"; then
      if command -v node >/dev/null 2>&1; then
        resolved="$(printf '%s' "$json" | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{const r=JSON.parse(s);const a=(r.assets||[]).find(x=>/^agy-powertools-v.*\.zip$/.test(x.name));if(a&&a.browser_download_url)console.log(a.browser_download_url);}catch{}})")"
      elif command -v python3 >/dev/null 2>&1; then
        resolved="$(printf '%s' "$json" | python3 -c "import json,re,sys; r=json.load(sys.stdin); print(next((a['browser_download_url'] for a in r.get('assets',[]) if re.match(r'^agy-powertools-v.*\.zip$', a.get('name',''))), ''))" 2>/dev/null || true)"
      fi
    fi
  fi

  if [[ -n "$resolved" ]]; then
    echo "$resolved"
  else
    echo "$fallback"
  fi
}

echo "=== Antigravity UI & Plugin Restore (macOS/Linux) ==="

# Step 1: Install agy-powertools
if [[ "$SKIP_PLUGIN_INSTALL" -eq 1 ]]; then
  echo "[Skip] Skipping agy-powertools installation (--skip-plugin-install)"
else
  ZIP_URL="$(resolve_powertools_url)"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[DryRun] Would download $ZIP_URL, unzip, and run install.sh"
  else
    if ! command -v curl >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
      echo "curl and unzip are required to download and extract agy-powertools." >&2
      exit 1
    fi
    TMP_DIR="$(mktemp -d)"
    trap 'rm -rf "$TMP_DIR"' EXIT
    ZIP_PATH="$TMP_DIR/agy-powertools.zip"
    EXTRACT_DIR="$TMP_DIR/extracted"
    echo "[Download] $ZIP_URL"
    curl -fsSL "$ZIP_URL" -o "$ZIP_PATH"
    mkdir -p "$EXTRACT_DIR"
    unzip -q "$ZIP_PATH" -d "$EXTRACT_DIR"

    INSTALL_SH="$(find "$EXTRACT_DIR" -maxdepth 3 -name 'install.sh' | head -n 1)"
    if [[ -z "$INSTALL_SH" ]]; then
      echo "install.sh not found inside extracted archive." >&2
      exit 1
    fi

    echo "[Install] Running $INSTALL_SH"
    (cd "$(dirname "$INSTALL_SH")" && sh ./install.sh)

    if [[ -f "$POWERTOOLS_RECEIPT" ]]; then
      echo "[OK] agy-powertools install receipt verified: $POWERTOOLS_RECEIPT"
    else
      echo "[Warn] install.sh finished, but receipt not found at $POWERTOOLS_RECEIPT"
    fi
  fi
fi

# Step 2: Merge native Antigravity UI settings
merge_json_file "$AGY_CONFIG_TARGET" "$AGY_UI_PATCH"

# Step 3: Merge Agy Powertools settings
merge_json_file "$POWERTOOLS_SETTINGS_TARGET" "$POWERTOOLS_PATCH"

# Step 4: Copy custom.css
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[DryRun] Would copy $CUSTOM_CSS_SRC -> $CUSTOM_CSS_TARGET"
else
  mkdir -p "$(dirname "$CUSTOM_CSS_TARGET")"
  backup_if_exists "$CUSTOM_CSS_TARGET"
  cp -f "$CUSTOM_CSS_SRC" "$CUSTOM_CSS_TARGET"
  echo "[OK] Copied custom.css -> $CUSTOM_CSS_TARGET"
fi

echo ""
echo "=== Restore Summary ==="
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "Mode: DryRun (no local files were modified)"
else
  echo "Mode: Applied"
  if [[ ${#BACKUPS[@]} -gt 0 ]]; then
    echo "Backups created:"
    for b in "${BACKUPS[@]}"; do
      echo "  - $b"
    done
  fi
fi
echo "Optional plugin note: Notion (antigravity-plugins-partners/plugin/notion) is NOT auto-installed; install & sign in via Antigravity Plugins Manager if needed."
echo "Next step: Restart Antigravity manually after your current session finishes to ensure plugins and all UI settings load cleanly."
