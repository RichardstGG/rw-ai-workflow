---
name: ai-setup
description: Prepare a repo (or a new machine) for the rw-herdr-workflow ai-run flow without adding any file to the repo's git history - per-project config and verify script under ~/automation, worktrees under ~/worktree, .git/info/exclude, local Claude permissions, Codex trust, the rw-* herdr core (hc) templates, GitHub labels. Use before the first "開跑 #N" in a repo, or when moving the workflow to another machine.
---

目標：讓 `ai-run` 能在這個 repo 跑，但不新增任何會被 git 追蹤的檔案。`S` 的定義同 `ai-run`。

## 0. 前置檢查（只讀）
- `git rev-parse --show-toplevel`、`git remote get-url origin`
- `hc server status`（herdr core 要在跑；所有 agent 都是 hc 的終端機）、`codex --version`、`codex login status`、`gh auth status`
- `claude plugin list`：這個專案同時啟用了 `rw-orca-workflow` 或舊的 `rw-ai-workflow` → 停下來，請使用者只留一個（README「Only one per project」）。它們的觸發語、設定檔和 worktree 都相同
- 可選：`agy --version`（review 與 agy work 需要）
- `$S/preflight.sh codex`、有裝 agy 再跑 `$S/preflight.sh agy`：用 hc 的環境（不讀 `.bashrc`）檢查 PATH、Codex 模型、agy 的首次設定與登入，一次列出所有問題；轉給使用者處理，不自行更換模型。派工時 `hc-spawn.sh` 會再檢查一次
- `gh repo view --repo <repo> --json defaultBranchRef,hasIssuesEnabled`
必要項目不符就停下來說明；Issues 未啟用要請使用者去 Settings 打開。可選工具沒裝只要告知會少哪個功能。

## 1. 盤點 repo 內的舊流程（只讀，不刪）
列出 repo 裡舊的分工檔案與段落：`.claude/skills/ai-run`、`scripts/ai/`、AGENTS.md／CLAUDE.md 的 Claude–Codex 分工段落、舊的 codex wrapper。
每項附路徑與建議：
- `scripts/ai/verify.sh` 這類專案自己的驗證腳本：可以留在 repo（plugin 會找到它），或搬到 `~/automation/projects/<owner>__<repo>/verify.sh`。
- 其他流程腳本與 ai-run skill：plugin 已取代，建議刪除（用另一個 PR，不在這一步做）。
- AGENTS.md 的 worker 段落：專案專屬的規則（例如特定工具鏈的測試指令）可以留著，worker 會一併遵守。
等使用者確認，這一步不修改任何檔案。

## 2. 安裝（只寫 repo 外的東西）
`$S/setup.sh`（冪等），它會：
- 建 `~/automation/{projects,task-state,logs}/<owner>__<repo>/` 與 `~/worktree/`（可用 `RW_HOME`、`RW_WORKTREES` 改位置）
- 從範本建立 `config.sh`（已存在就不動）
- 把 `.tmp/ .codex/ .claude/settings.local.json` 寫進 `.git/info/exclude`（只在本機，主 checkout 與所有 worktree 共用）
- 合併 Claude 權限到 `.claude/settings.local.json`（只新增，不刪使用者原有規則）
- 在 `~/.codex/config.toml` 信任主 checkout（先備份；Codex 對 worktree 的信任以主 repo 為準）
- 把 hc template（`rw-codex`、`rw-claude`、`rw-claude-opus`、`rw-agy-work`、`rw-agy-review`、`rw-agy-review-lite`）裝到 `~/.config/herdr-core/templates/`，填入本 plugin `scripts/` 的絕對路徑；被改過的舊檔先備份成 `.bak.rw-herdr-workflow`。plugin 更新後路徑會變，要重跑 setup。
hc server 沒在跑時 setup 會以 1 結束：請使用者 `hc server start`。跑完把輸出告訴使用者。
另外提醒使用者：claude 第一次在新的 worktree 啟動時會問要不要信任資料夾，終端機會停在 blocked，要 attach 進去選擇。claude 信任上層資料夾就涵蓋子資料夾，所以可以先在 `~/worktree` 跑一次 `claude` 並選信任。agy 不用處理：`agy-launch.sh` 會自動把該 issue 的 worktree 加進 agy 的 `trustedWorkspaces`，cleanup 時再移除。
從 `rw-ai-workflow` 或 `rw-orca-workflow` 換過來：照 README 的「Switch from another version」做。

## 3. 專案專屬設定
- 編輯 `~/automation/projects/<owner>__<repo>/config.sh`：base branch、Codex sandbox 要不要網路、要額外寫入的目錄（SDK、套件快取）、agy 要額外讀取的目錄、`RW_VERIFY`（預設 `host`：issue 完成後在 host 跑完整 verify；repo 的 PR 已有 CI 而且涵蓋 verify 的內容時可設 `ci`，host 只做輕量檢查，改等 PR 的 CI）、`RW_AUTO_MERGE`（預設 `false`；`true` 時 CI（`RW_VERIFY=ci`，至少要有一個 check 成功）或 host verify 通過、agy APPROVE、沒碰到人工審查清單的 PR 會自動 merge）與 `RW_HUMAN_REVIEW`（一律要使用者審的路徑：架構文件、依賴清單與 lockfile、簽章／發版設定、migration）、`RW_CODEX_HOOKS`（預設 `false`：worker 不載入 Codex hooks，不影響使用者平常的 Codex）、`RW_AGY_SEARCH`（預設 `false`：agy 的網路搜尋直接拒絕、不詢問；**問使用者**要不要開，`true` 只開放 `search_web`）。agy 的 model 寫在 `~/.config/herdr-core/templates/rw-agy-*.md` 的 `command` 裡（重跑 setup 會覆蓋，覆蓋前會備份）；Codex 的 model 與 effort 寫在 `~/.codex/config.toml`（`codex-launch.sh` 不接受參數）；實作的模型通常由 ai-run 依 issue 決定（task-state 的 `WORK_MODEL`），template 只是預設。依專案工具鏈判斷，把設定與理由告訴使用者。
- 使用者要開 `RW_AUTO_MERGE=true` 時：
  - 問使用者哪些是核心文件，寫進 `RW_HUMAN_REVIEW`。
  - 檢查 `AGENTS.md`／`CLAUDE.md` 有沒有相反的規定（例如「PR 一律由 maintainer 合併」），有就提醒使用者，由使用者決定怎麼改。
  - 說明並取得明確同意後才跑 `$S/setup.sh --allow-auto-merge`：Claude Code 的 auto mode 會忽略以萬用字元開頭的 allow 規則，所以 `auto-merge.sh` 平常由分類器判斷，時好時壞；這個選項用完整路徑放行這一支腳本（條件檢查都在腳本裡），`gh pr merge` 仍然禁止。同意一次即可，plugin 更新後重跑 `$S/setup.sh` 會自動換成新路徑。
- verify 腳本：repo 已有 `scripts/ai/verify.sh` 就沿用；沒有就參考 CI 設定寫一份 `~/automation/projects/<owner>__<repo>/verify.sh`：
  - 鏡像 CI 中 Linux 能跑的子集，不比 CI 嚴；從 repo 根目錄執行（`$S/verify.sh` 會先 cd 過去）。
  - 支援 `--sandbox`：需要 socket／D-Bus／網路的步驟在 sandbox 模式下跳過，印出 `ENV_LIMITED: skipped <step>`。
  - 最後印 `verify OK`。
  寫完在 host 跑一次 `$S/verify.sh`，把結果告訴使用者。
- 建置輸出目錄（build/、target/ 等）若沒被 .gitignore 涵蓋，加進 `.git/info/exclude`，不要改 .gitignore。

## 4. 需使用者同意後才做
建立 labels：`ai:proposed` `ai:ready` `ai:in-progress` `ai:review` `ai:changes` `ai:blocked` `ai:human-review` `ai:verify`（`gh label create ... --repo <repo>`，已存在就略過）。

## 5. 回報
用表格列出每步結果、建立或修改的檔案（全部在 repo 外，或在 git 不追蹤的檔案裡）、備份檔、待使用者決定的事。
