# Antigravity UI & 插件复刻操作指南（Agent 执行版）

本指南面向运行在新机器上的 **Antigravity Agent**（或本地自动化助手）。请严格按以下边界与步骤将本仓库的界面设置、插件与自定义 CSS 从 0 复刻到当前机器。

---

## 1. 复刻范围与安全红线

### 需要复刻的内容
1. **Agy Powertools 插件**：从 `configs/plugins-manifest.json` 指定的官方仓库（`WhiteBr1ck/agy-powertools`）下载正式 Release 并通过其自带安装器安装。
2. **Antigravity 原生界面设置**：深度合并 `configs/agy-ui-settings.json` 到 `~/.gemini/config/config.json`（深色模式、高对比度、字号 `16`、对话宽度、上下文指示器、详细步骤、音效等，并启用 `agy-powertools` 与内置 `swarm`）。
3. **Agy Powertools 可移植界面设置**：深度合并 `configs/powertools-settings.json` 到 `~/.gemini/antigravity/plugin_data/agy-powertools/settings.json`。
4. **Claude Code 桌面端风格输入框 CSS**：复制 `configs/custom.css` 到 `~/.gemini/antigravity/plugin_data/agy-powertools/custom.css`。

### 严禁触碰或覆盖的内容
- **绝对不要**修改、覆盖或删除历史会话目录（`~/.gemini/antigravity/conversations/`、`brain/`、`conversation_summaries.db` 等）。
- **绝对不要**覆盖用户的账号登录态、OAuth 凭据、代理配置、SSH 账户或机器唯一标识（如 `remoteControlHostname`、`installation_id`）。
- **绝对不要**覆盖目标机器的安全/权限策略（如 `permissionPreset`、`autoExecutionPolicy`、`nonWorkspaceFileAccessPolicy`、`enableTerminalSandbox`）。
- **绝对不要**修改 Antigravity 安装包（`app.asar`）。
- **绝对不要**在执行过程中强杀或强制重启正在承载当前对话的 Antigravity 桌面进程。

---

## 2. 执行步骤

### 第一步：确认仓库路径与前置预览（推荐）
在仓库根目录下，先执行一次 Dry-Run 预览，确认脚本语法和目标路径无误：

- **Windows (PowerShell)**：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\restore.ps1 -DryRun
  ```
- **macOS / Linux (Bash)**：
  ```bash
  bash ./scripts/restore.sh --dry-run
  ```

### 第二步：执行复刻安装

- **Windows (PowerShell)**：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\restore.ps1
  ```
- **macOS / Linux (Bash)**：
  ```bash
  bash ./scripts/restore.sh
  ```

> 说明：
> - 脚本会自动从 `WhiteBr1ck/agy-powertools` 的 GitHub Releases 拉取最新版（若 API 访问受限，自动回退到已验证的 `v2.19.19` 下载地址），并运行其官方 `install.ps1` / `install.sh`。
> - 所有被修改的本地文件（`config.json`、`settings.json`、`custom.css`）在写入前都会生成带时间戳的 `.bak.<YYYYMMDD-HHmmss>` 备份。
> - `scripts/restore.ps1` 强制以无 BOM UTF-8 写入 JSON，确保在 PowerShell 5.1 下也不会破坏 JSON 解析。

---

## 3. 执行后校验（必做）

脚本退出码为 `0` 后，运行以下校验命令确认所有关键文件状态正确：

### Windows (PowerShell)
```powershell
$receipt = Get-Content -Raw -Encoding UTF8 "$env:USERPROFILE\.gemini\config\plugins\agy-powertools\.agy-install.json" | ConvertFrom-Json
$cfg = Get-Content -Raw -Encoding UTF8 "$env:USERPROFILE\.gemini\config\config.json" | ConvertFrom-Json
$pt = Get-Content -Raw -Encoding UTF8 "$env:USERPROFILE\.gemini\antigravity\plugin_data\agy-powertools\settings.json" | ConvertFrom-Json
$cssExists = Test-Path "$env:USERPROFILE\.gemini\antigravity\plugin_data\agy-powertools\custom.css"

[pscustomobject]@{
  PowertoolsVersion = $receipt.version
  ThemeMode         = $cfg.userSettings.themeMode
  FontSize          = $cfg.userSettings.fontSize
  PowertoolsEnabled = $pt.enabled
  CustomCssEnabled  = $pt.customCssEnabled
  CustomCssExists   = $cssExists
} | Format-List
```

### macOS / Linux (Bash)
```bash
node -e '
const fs = require("fs"), path = require("path"), os = require("os");
const h = os.homedir();
const r = JSON.parse(fs.readFileSync(path.join(h, ".gemini/config/plugins/agy-powertools/.agy-install.json"), "utf8"));
const c = JSON.parse(fs.readFileSync(path.join(h, ".gemini/config/config.json"), "utf8"));
const p = JSON.parse(fs.readFileSync(path.join(h, ".gemini/antigravity/plugin_data/agy-powertools/settings.json"), "utf8"));
const css = fs.existsSync(path.join(h, ".gemini/antigravity/plugin_data/agy-powertools/custom.css"));
console.log({
  PowertoolsVersion: r.version,
  ThemeMode: c.userSettings?.themeMode,
  FontSize: c.userSettings?.fontSize,
  PowertoolsEnabled: p.enabled,
  CustomCssEnabled: p.customCssEnabled,
  CustomCssExists: css
});
'
```

期望结果：
- `PowertoolsVersion` 非空（如 `2.19.19` 或更新版本）
- `ThemeMode`: `THEME_MODE_DARK`、`FontSize`: `16`
- `PowertoolsEnabled`: `true`、`CustomCssEnabled`: `true`、`CustomCssExists`: `true`

---

## 4. 完成后给用户的提示模板

校验全部通过后，向用户汇报结果，并明确提醒以下 3 件事：
1. **重启生效**：请用户在当前对话结束后，手动关闭并重新打开 Antigravity 客户端，使新安装的 `agy-powertools` 插件与全部原生配置完整加载（`custom.css` 在插件运行后约 4 秒热生效）。
2. **可选插件（Notion）**：若新机器也需要 Notion 集成（`antigravity-plugins-partners/plugin/notion`），请在 Antigravity 的 **Plugins Manager** 中手动点击安装并登录授权。
3. **权限策略按需确认**：本次迁移刻意没有覆盖新机器的权限预设（Permission Preset）与沙箱设置，请在 **Settings** 中按需自行选择。
