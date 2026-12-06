# Git 工作流与仓库约定

本仓库（`TomatoBar-Personal`）以本地 SSD 上的 **`~/Developer/TomatoBar`** 作为唯一正式开发目录，脱离 Google Drive / iCloud Drive 实时同步，以 Git 与 GitHub 作为源码与版本唯一真相源。

## 1. 目录与职责划分

| 载体 | 职责 | 禁止事项 |
|---|---|---|
| 本地主仓 `~/Developer/TomatoBar` | 日常开发、构建、隔离测试与审查 | 禁止迁回 Google Drive / iCloud Drive 实时同步目录 |
| GitHub `origin`（`mikilolipop/TomatoBar-Personal`） | 源码主线、Release 安装包、GitHub Pages 官网（`gh-pages`） | 禁止提交真实个人 `sessions.json`、证书/密钥或隐私信息 |
| GitHub `upstream`（`ivoronin/TomatoBar`） | 只读追踪上游基线与参考对照 | **严禁向 `upstream` 执行任何 `push`** |
| Google Drive / 本地 `~/Backups/` | 离线冷备份归档（Git bundle、未跟踪资料归档、加密/离线数据快照） | 不再作为活跃 `.git` 工作区的实时同步介质 |

## 2. 分支模型

- **`main`（默认分支 / 个人版主线）**：
  - 始终保持可构建、测试全绿。
  - 常规开发在主题分支完成后并入 `main`；**禁止 `--force` / `--force-with-lease` 强推或改写 `main` 历史**。
- **`upstream/main`（上游只读参考）**：
  - 仅通过 `git fetch upstream` 同步上游更新用于比对与借鉴，不直接在其上提交。
- **`feature/personal-focus`（历史开发线）**：
  - 保留 V1.0–V1.5 历史提交记录以便追溯，不再作为默认开发分支。
- **主题分支（短期工作分支）**：
  - `fix/*`：缺陷修复（如 `fix/timer-pause-edge`）
  - `feat/*`：新功能与视觉增强（如 `feat/dark-mode`）
  - `exp/*`：探索性实验（如 `exp/pet-motion-tune`）
  - 合并入 `main` 并验证后应及时清理已合并分支。

## 3. 并行开发与 `git worktree`

- **不要让两个会话或 Agent 同时修改同一个工作目录**，避免相互覆盖文件与构建状态。
- 需要并行任务时，按需使用 `git worktree` 为独立主题分支创建临时工作树，各自分支独立提交与验证后再合并回 `main`：

```sh
git worktree add ../TomatoBar-wt-fix fix/my-issue
# 完成后回到主工作区合入并清理：
git worktree remove ../TomatoBar-wt-fix
```

## 4. 验证门禁与独立审查

提交或合入 `main` 前，在 `~/Developer/TomatoBar` 运行完整验证（测试只使用隔离临时目录，不触碰真实容器数据）：

```sh
sh scripts/test.sh
sh scripts/build.sh
TOMATOBAR_BUILD_DIR=/tmp/TomatoBar-personal-build sh scripts/test-bridge.sh
sh scripts/test-launch-context.sh
```

- 重要改动、跨模块重构或发版前，应安排独立审查者基于源码、`git diff` 与真实命令输出进行复核，未实测不得宣称通过。
- CI（`.github/workflows/main.yml`）会在 `push` 到 `main`、分支、`v*` 标签及 `pull_request` 时自动运行验证；普通 `main` 推送仅跑构建与测试校验，不会触发正式 Release 或覆盖官网。

## 5. 发版与安装批准边界

以下操作**必须由用户明确批准后方可执行**：

1. 修改 `TomatoBar.xcodeproj/project.pbxproj` 的营销版本号或构建号；
2. 替换安装 `/Applications/TomatoBar Personal.app`（日常调试请使用 `scripts/dev-run.sh` 在 `/tmp` 启动）；
3. 创建/修改 `v*` GitHub Release 或执行 `scripts/deploy-site.sh` 部署 `gh-pages` 官网。

## 6. 历史与数据保护原则

- **保留上游提交历史**：不压缩或重写自 `ivoronin/TomatoBar` 继承的提交链与历史 `v*` 标签。
- **不改历史验收证据**：`docs/V1.x更新说明.md`、`docs/个人版使用与验证.md`、`design-qa.md` 及历史桌面宠预览目录（`SproutAnimationV2_Previews/`、`SproutAnimationV3_Previews/`、`TomyAnimationV7_Previews/`、`docs/desktop-pet-vnext/`、`docs/pet_designs/`）按时点记录保留，不擅自改写或删除。
- **真实学习数据隔离**：`sessions.json`、`sessions.pre-*.json` 与本地密钥/证书由 `.gitignore` 严格拦截（仅 `demo/sessions.json` 示例数据允许入库）。
