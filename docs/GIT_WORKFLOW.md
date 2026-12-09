# Git 工作流与仓库约定

本仓库（`TomatoBar-Personal`）以本地 SSD 上的 **`~/Developer/TomatoBar`** 作为唯一正式开发目录，脱离 Google Drive / iCloud Drive 实时同步，以本地 Git 保存未发布候选和完整历史，以 GitHub `origin` 公开已获批准的主线与发布。

## 1. 目录与职责划分

| 载体 | 职责 | 禁止事项 |
|---|---|---|
| 本地主仓 `~/Developer/TomatoBar` | 日常开发、构建、隔离测试与审查 | 禁止迁回 Google Drive / iCloud Drive 实时同步目录 |
| GitHub `origin`（`mikilolipop/TomatoBar-Personal`，公开） | 已获批准推送的源码主线、Release 安装包、GitHub Pages 官网（`gh-pages`） | 未推送的候选不在远程分支备份范围内；禁止提交真实个人 `sessions.json`、证书/密钥或隐私信息 |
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
  - 默认只在本地工作；按单一目的暂存和提交，优先用 `fix:`、`feat:`、`test:`、`docs:` 或 `ci:`。提交前检查 `git diff --cached`，不要无差别暂存文件。
  - 验证与审核通过后，保留可恢复检查点再提出合入 `main`；不为统一提交格式重写历史，也不擅自删除历史引用。

## 3. 并行开发与 `git worktree`

- **不要让两个会话或 Agent 同时修改同一个工作目录**，避免相互覆盖文件与构建状态。
- 需要并行任务时，按需使用 `git worktree` 为独立主题分支创建临时工作树，各自分支独立提交与验证后再合并回 `main`：

```sh
git worktree add ../TomatoBar-wt-fix fix/my-issue
# 完成后回到主工作区合入并清理：
git worktree remove ../TomatoBar-wt-fix
```

## 4. 验证门禁与独立审查

提交或合入 `main` 前，在 `~/Developer/TomatoBar`或经批准的隔离工作树运行完整验证（可覆盖同一 `TOMATOBAR_BUILD_DIR`，不从此处启动真实应用）：

```sh
sh scripts/test.sh
sh scripts/build.sh
sh scripts/test-bridge.sh
sh scripts/test-launch-context.sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest -v Tests.MCPReview.test_bridge_server
```

- 重要改动、跨模块重构或发版前，应安排独立审查者基于源码、`git diff` 与真实命令输出进行复核，未实测不得宣称通过。
- CI（`.github/workflows/main.yml`）在分支、`v*` 标签的推送与 `pull_request` 时运行验证。令牌对仓库为只读，不创建 Release、不部署 Pages。CI 包含离线合成 MCP 测试，但不证明账号工具可见、真实 Mac 倒计时可用或发布包已签名安装。

## 5. 发版与安装批准边界

以下操作**必须由用户明确批准后方可执行**：

1. 推送任意远程分支或标签、删除远端引用，或修改/发布 GitHub Release。无明确授权时本地校验和提交，**不推送**；不执行可能推送的 `scripts/deploy-site.sh`；
2. 修改 `TomatoBar.xcodeproj/project.pbxproj` 的营销版本号或构建号；
3. 替换安装 `/Applications/TomatoBar Personal.app`。隔离验收使用独立 Bundle ID/合成数据，不运行可能退出正式进程并共用正式容器的 `scripts/dev-run.sh`。

## 6. 历史与数据保护原则

- **保留上游提交历史**：不压缩或重写自 `ivoronin/TomatoBar` 继承的提交链与历史 `v*` 标签。
- **不改历史验收证据**：`docs/V1.x更新说明.md`、`docs/个人版使用与验证.md`、`design-qa.md` 及历史桌面宠预览目录（`SproutAnimationV2_Previews/`、`SproutAnimationV3_Previews/`、`TomyAnimationV7_Previews/`、`docs/desktop-pet-vnext/`、`docs/pet_designs/`）按时点记录保留，不擅自改写或删除。
- **真实学习数据隔离**：`.gitignore` 排除 `sessions.json`、`sessions.pre-*.json`、配对文件和常见凭据（仅根目录的 `demo/sessions.json` 是受控示例例外）。忽略模式不是保密保证：不会移除已跟踪文件，也不能防止强制暂存。提交前按路径检查，并确认暂存内容来自合成数据。

## 7. 本地检查点与恢复

- 改动前记录当前提交与 tree SHA、工作区状态、分支/标签/worktree/stash。不要覆盖现有改动；未跟踪素材和实验配置要独立列清单。通过验证的候选可用本地带注释标签 `checkpoint/<日期>-<短SHA>` 标记（不是 `v*` 发布标签）。
- 冷备到已批准的本机私有目录。先给备份目录收紧访问权限；检查 Git 历史及所有将纳入的引用不含敏感内容，再用 `git bundle create "$bundle" --all` 保存引用可达的源码与历史，记录 `git bundle list-heads "$bundle"` 和 `shasum -a 256 "$bundle"`。检查点和 README 不替代归档；同盘备份也不能抵御整机故障。
- 恢复时在全新目录以 `git clone --mirror "$bundle" "$mirror"` 导入；用 `git -C "$mirror" fsck --full` 验证，并将引用和目标的 commit/tree 与清单逐项比对。再用独立 clone checkout 目标提交，重跑第 4 节门禁。需要撤销实现时，优先新建分支从已验证的提交重建，或审查后用 `git revert` 追加撤销提交，不抹掉在用主线或未提交修改。
- Bundle 不包含未提交文件、reflog、私有插件设置、应用程序包、真实用户记录或签名身份。分别记录覆盖范围、存处、最后检查时间和是否真正演练过恢复；私有记录单独加密，不进 Git。上传、迁移、保留期调整及删除历史资产需另获授权。
