# agy_ui_refine

用于在一台**刚安装好 Google Antigravity 的新电脑**上，从 0 复刻当前桌面端的界面设置、核心插件与输入框外观改造（**不包含**历史会话记录、账号登录态、本地权限策略与敏感凭据）。

---

## 复刻范围说明

| 类别 | 是否复刻 | 对应文件 / 位置 |
| --- | --- | --- |
| Antigravity 原生界面设置（深色主题、高对比度、字号 16、上下文指示器等） | ✅ 深度合并复刻 | [configs/agy-ui-settings.json](configs/agy-ui-settings.json) → `~/.gemini/config/config.json` |
| `agy-powertools` 插件安装（从官方 GitHub Release 安装） | ✅ 自动安装 | [configs/plugins-manifest.json](configs/plugins-manifest.json) |
| 内置 `swarm` 插件启用状态 | ✅ 自动启用 | `configs/agy-ui-settings.json` |
| `agy-powertools` 界面/布局/汉化/统计胶囊设置 | ✅ 深度合并复刻 | [configs/powertools-settings.json](configs/powertools-settings.json) → `~/.gemini/antigravity/plugin_data/agy-powertools/settings.json` |
| Claude Code 桌面端风格样式（单层无割裂圆角输入框、正文 760px 列宽与 1.64 行高、行内代码胶囊、表格防破栏、用户气泡/工具行/侧栏几何细节优化） | ✅ 直接覆盖（先备份） | [configs/custom.css](configs/custom.css) → `~/.gemini/antigravity/plugin_data/agy-powertools/custom.css` |
| `Notion` 插件（Official Marketplace） | ℹ️ 清单记录，按需手动安装并授权 | `antigravity-plugins-partners/plugin/notion` |
| 历史聊天记录、账号/OAuth、本地权限策略、代理/SSH 配置 | ❌ 刻意排除 | 保留新机器原有环境与安全边界 |

---

## 方式一：让新电脑上的 Antigravity 自动复刻（推荐）

在新电脑安装并登录好 Antigravity 后，直接把下面这段提示词发给它即可：

> 请帮我从 `https://github.com/drunk-cat423/agy_ui_refine` 复刻我的 Antigravity 界面、插件与输入框外观配置。先克隆仓库到临时目录并阅读 `AGENT_RESTORE.md`，然后按指南执行对应系统的恢复脚本并完成校验。不要覆盖我的历史会话、账号或权限策略，也不要强行关闭当前 Antigravity 窗口；完成后告诉我结果以及需要手动重启的提示。

---

## 方式二：手动一键脚本恢复

先克隆本仓库到本地：

```bash
git clone https://github.com/drunk-cat423/agy_ui_refine.git
cd agy_ui_refine
```

### Windows（PowerShell）

```powershell
# 1. 可选：先预览将要执行的操作（不修改任何文件）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\restore.ps1 -DryRun

# 2. 执行完整恢复（自动安装 agy-powertools + 合并配置 + 写入 custom.css）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\restore.ps1
```

常用参数：
- `-DryRun`：演练模式，只打印拟执行的改动。
- `-SkipPluginInstall`：跳过 `agy-powertools` 下载安装，仅合并配置与 CSS（适合已装过插件只想同步外观时使用）。
- `-PowertoolsVersion 2.19.19`：指定安装某个固定版本的 `agy-powertools`（默认 `latest`）。

### macOS / Linux（Bash）

```bash
# 1. 可选：演练模式
bash ./scripts/restore.sh --dry-run

# 2. 执行完整恢复
bash ./scripts/restore.sh
```

常用参数：`--dry-run`、`--skip-plugin-install`、`--powertools-version <tag>`。

> 脚本执行完后，**手动重启一次 Antigravity** 即可让插件与所有设置完整生效；之后对 `custom.css` 的修改会在约 4 秒内热重载。

---

## 界面样式微调（`configs/custom.css`）

本仓库中的 [configs/custom.css](configs/custom.css) 对照 Claude Code 桌面端做了以下安全、零全局串色风险的优化：
1. **单层平滑圆角输入框**：消除 Antigravity 原生外层 `.surface-composer` 与内层 `.surface-composer-card` 的双层套框，改用实色 `1px` `box-shadow` 细框与透明内层卡片，避免 Windows 小数倍 DPI 下圆角发细割裂，底部工具条同步 `6px`/`8px` 小圆角；
2. **回答正文排版、暖灰层级与行内代码胶囊**：锁定 `760px` 黄金阅读列宽、调整行高为 `1.64`、标题字重 `580`、加粗字重 `600`，柔和区分正文与标题/引用/代码块/表格层级，并为行内 `` `code` `` 增加自适应细框胶囊（代码块保持 `1.5` 紧凑行高）；
3. **Markdown 表格宽度收敛**：取消回复区宽表格的左右破栏溢出，使其与正文阅读列等宽对齐、不再遮挡左侧对话导航点，并保留表格内部横向滚动；
4. **用户气泡、工具折叠行与侧栏细节**：去掉用户气泡外层多余套框并统一 `10px` 圆角（保留原版配色），工具/思考折叠行仅通过透明度静默降噪（`0.68` → 悬停/展开 `1`），侧栏行统一 `6px` 圆角与长标题右侧渐隐淡出，并启用细滚动条。

顶部提供可调参数方便按需微调：

```css
--claude-composer-min-height: 68px !important;             /* 默认高度 */
--claude-composer-max-height: min(320px, 40vh) !important; /* 自动撑开上限 */
--claude-composer-radius: 12px !important;                 /* 卡片圆角 */
--claude-prose-max-width: 760px !important;                /* 回复正文最大列宽 */
--claude-prose-line-height: 1.64 !important;               /* 回复正文行高 */
--claude-prose-heading-weight: 580 !important;             /* 标题字重 */
--claude-prose-bold-weight: 600 !important;                /* 正文加粗字重 */
```

---

## 后续如何将本机新修改同步回本仓库

如果以后你在当前电脑上又调整了 `custom.css` 或 Powertools 设置，只需把最新文件复制回仓库并 `git push`：

```powershell
# Windows 示例：同步最新 custom.css 回仓库
Copy-Item "$env:USERPROFILE\.gemini\antigravity\plugin_data\agy-powertools\custom.css" .\configs\custom.css -Force
git add configs/custom.css
git commit -m "chore: update custom.css"
git push
```

*(如同时调整了 `settings.json` 或 `config.json` 的界面开关，请只同步对应的非敏感 UI 字段到 `configs/powertools-settings.json` / `configs/agy-ui-settings.json`，切勿直接把完整本地文件覆盖提交，避免泄漏账号或代理配置。)*

---

## 回滚与卸载

- **仅关闭自定义输入框样式**：在 Antigravity 中打开 **Powertools → 设置 → 常规 → 关闭「自定义 CSS」**，样式会立刻撤回（文件保留）。
- **恢复覆盖前配置**：每次运行 `restore.ps1` / `restore.sh` 时，都会在原文件同目录生成带时间戳的备份（如 `config.json.bak.20261206-121000`），重命名覆盖回去即可。
- **彻底卸载 `agy-powertools`**：参考 [WhiteBr1ck/agy-powertools](https://github.com/WhiteBr1ck/agy-powertools) 仓库中的 `uninstall.ps1` / `uninstall.sh`。
