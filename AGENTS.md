# TomatoBar Personal 开发指南

macOS 菜单栏番茄钟，使用 SwiftUI 和 AppKit。默认保留无声置顶提醒、中文界面、Garden 像素画与 Tomy 动画。开发请求应完成实现、验证和交付。用户只要解释、审查或计划时，按要求停在那一步。

## 先确定改哪一份

改文件前，在目标目录核对仓库、分支和本地改动。嵌套仓库有独立的暂存区与远端。

```sh
git rev-parse --show-toplevel
git status --short --branch
git log -5 --oneline
git remote -v
```

- 本机主目录是 `~/Developer/TomatoBar`。需求涉及像素工作台时，先查当前提交是否有 `TomatoBar/TaskWorkspace.swift`。若没有，再核对 `qa_output/pixel-task-workspace/TomatoBar` 和 `feat/pixel-task-workspace`（如存在）。不在旧分支重复实现，不擅自切换工作树。
- 阅读目标分支 [最新交接](docs/HANDOFF.md) 的相关条目。用代码、调用点和测试核实当前行为。已安装 App、当前工作树、GitHub `main` 和最近一次 Release 可能各不相同。版本分别核对工程设置和安装包 Info.plist，以提交号和构建来源辨认代码。
- 按需查 [已知问题](docs/BACKLOG.md)、[产品决策](docs/USER_FEEDBACK.md) 和 [分支与发布规则](docs/GIT_WORKFLOW.md)。发现已有改动先检查范围。可独立完成的继续做，遇到无法安全分离的冲突才暂停相关部分。

## 怎样推进

1. 把需求写成可观察的结果。修复缺陷时先复现，找出哪个状态变化首次偏离预期，尽量先加能失败的回归用例。界面参考要看操作顺序、取消、返回后的状态和不同入口之间的同步。
2. 从触发入口追到状态、持久化和显示。修正共同原因，让各入口复用同一规则。复用已有组件，不顺带重构无关代码。
3. 小改动直接完成。跨模块改动先简述影响和验收办法，分步验证后一次交付。对可逆细节沿用项目惯例。只在目标有实质歧义、可能丢数据或缺少必要授权时询问。
4. 工具失败时记录第一处有效错误，区分代码、依赖、权限、签名和设备问题。换用获准的等效路径，继续不受影响的验证。替代验证要注明差异，保留失败证据。

## 从哪里查

下表 Swift 文件均位于 `TomatoBar/`。带条件的能力仅适用于已经实现它的分支。

| 要改的行为 | 优先查看 |
|---|---|
| 开始、暂停、到点、恢复、保存 | `Timer.swift` 的 `TBTimer` 协调 `State.swift` 的 `FocusState` 与 `Log.swift` 的 `FocusStore` |
| 主窗口、菜单栏、快捷键、提醒 | `MainWindow.swift`、`View.swift`、`App.swift`、`Notifications.swift`、`LaunchContext.swift` |
| 像素工作台分支的任务、标尺与圆盘 | `TaskPlanning.swift` 管规则，`TaskWorkspace.swift` 管交互，`TBTimer` 共享本轮草稿 |
| 统计、图表、记录编辑、桌宠 | `Analytics.swift`、`FocusCharts.swift`、`FocusSheets.swift`、`View.swift`、`TomyPetModel.swift`、`TomyDesktopPet.swift` |
| 助手提案、授权、回执、本机计时 | `BridgeContract.swift`、`BridgeCoordinator.swift`、`BridgeViews.swift`、`ChatGPTFocusBridge.swift` 和仓库根下的 `plugins/tomatobar-assistant/` |

## 不能破坏的行为

- **计时**　依赖时间的领域操作由调用方传入时间，`State.swift` 内禁止取 `Date()`。只累加有效专注段（segment），暂停时关闭，结束不早于开始且受有效 deadline 限制。异常恢复暂停在 checkpoint。暂停、休息、离线不计时。保留已有单调时钟校验，系统时间跳变不得增加时长或提前完成。
- **界面**　主窗、弹窗、快捷键和桌宠观察同一轮计时。临时调时不写回默认偏好，不放宽助手限额。验证切换入口后任务与时长一致，取消不留记录，重复操作不重复保存。关闭编辑器时保护未保存草稿。
- **统计**　首标签决定唯一分类，无标签归「未分类」。周一为首日，首周至少四天。按日历边界切分跨日记录，遵守时区和夏令时。仅时长补录不能虚构时段。先过滤再汇总，最后舍入（半秒向上），分类、来源与总计要对得上。
- **存储**　编辑先成功落盘再公布新状态。原子替换，保留迁移备份。损坏或不支持的格式不得当空库覆盖，加载失败阻止新计时。已有写锁和版本冲突检查不得绕过。保存失败时保留待重试内容，禁止继续触发成功后的副作用。
- **助手**　区分生成提案、确认写入、配对计时。保持来源隔离、授权范围、提交时的到期复核和幂等。一次授权不得沿用到下一轮。拒绝、过期或写入失败不得产生成功回执。默认不连接真实客户端或启用干扰拦截。

## 按改动选择验证

改动前运行 `sh scripts/test.sh` 确认基线，提交前再跑，**不通过不得提交**。只读咨询按需取证。看退出码和末行结果，避免用管道掩盖失败。旧的 PASS 数不能代替本次结果。

| 改动 | 增加的检查 |
|---|---|
| 文档和命令 | 核对路径、脚本参数、风险说明及 `git diff --check`。不为验证文档执行部署命令 |
| 领域、任务、统计 | 在 `Tests/main.swift` 内联构造合成记录。按影响覆盖边界、跨日、重复操作、时钟跳变与舍入 |
| 存储与迁移 | 验证损坏、冲突、重试与旧数据兼容。分支含 `scripts/test-storage-consistency.sh` 时运行它 |
| UI、计时桥接或依赖 | 运行下方构建与桥接检查。交互变动另做隔离 UI 验收 |
| 启动、登录、URL、退出 | `sh scripts/test-launch-context.sh` 只验证合成事件。实际登录和睡眠唤醒另测 |
| 助手或授权 | `python3 Tests/MCPReview/test_bridge_server.py` 只测离线协议。涉及 Swift 端加桥接，若脚本支持，在下方子 shell 中加跑 `sh scripts/test-bridge.sh --consent` |
| 合入主线或发版 | 执行 [完整验证与审查](docs/GIT_WORKFLOW.md)，核对目标提交的 CI。构建、签名信任、实际安装和界面效果需分别验证 |

构建和桥接共用同一个**新建**目录，`build.sh` 会清理构建产物。新增 Swift 文件时同时检查 Xcode target 和各测试脚本显式列出的源文件。

```sh
(
  set -eu
  work=$(mktemp -d -t tomatobar-check)
  export TOMATOBAR_BUILD_DIR="$work/build" TOMATOBAR_QA_ROOT="$work/qa"
  mkdir "$TOMATOBAR_QA_ROOT"
  sh scripts/build.sh
  sh scripts/test-bridge.sh
  sh scripts/test-launch-context.sh
)
```

## 隔离与实机验证

- 默认只用临时目录和合成数据。不得读取、复制或修改真实 `sessions.json` 做测试。不要触碰原版 `~/Library/Containers/com.github.ivoronin.TomatoBar`。不让新旧进程共用存储或桥接目录。
- **`scripts/dev-run.sh` 会尝试退出现有实例，且使用正式数据。** 只有明确授权操作正式环境才考虑该路径。禁止强杀绕过未保存保护。CI 临时重签的产物只用于构建检查。
- 需要交互时，用独立标识构建。以下示例只构建，不启动。不要覆盖 `PRODUCT_NAME`，否则可能与 LaunchAtLogin 辅助程序冲突。`scripts/seed-qa.py` 只写 QA12，不能拿来初始化 QA13。

```sh
xcodebuild -project TomatoBar.xcodeproj -scheme TomatoBar -configuration Release \
  -derivedDataPath "$(mktemp -d -t tomatobar-ui)" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  PRODUCT_BUNDLE_IDENTIFIER=com.dilyar.TomatoBarPersonal.QA13 ONLY_ACTIVE_ARCH=NO build
```

- 启动前核对签名、沙盒、容器、登录辅助和桥接路径。正式标识为 `com.dilyar.TomatoBarPersonal`。QA 与正式版可能同名，System Events 的 PID 或 Bundle ID 可能误指正式版。自动化前排除同名实例并逐次确认测试窗口和合成标记。身份不明立即停手，不为测试擅自关闭正式版。
- 验证一条完整操作路径和最相关的异常路径。例如从底部标尺调到 65 分钟，切到圆盘，进入休息再返回，确认仍为 65 分钟且默认值未改。布局用实际渲染核对，操作用状态变化核对。无权限时如实标明未测范围。

## 提交与交接

- 在目标分支检查 `git diff` 和 `git diff --cached`，按路径暂存本次改动，复查 `git diff --cached --check` 与文件清单。保护已有暂存项，不全量暂存。不并行写同一工作树。需要并行写入时使用独立分支与 worktree。除非用户明确要求，不执行 `git checkout .`、`git clean -fd` 或 `git reset --hard`。
- 完成改动后在授权范围内提交并推送，提交信息用英文，保留必要的中文术语。仅推送到核实过的 `origin`（`mikilolipop/TomatoBar-Personal`）及获准分支。核对远端提交号。不得推送到 `upstream`（`ivoronin/TomatoBar`），禁止强推主线。推送受阻时保留本地成果并说明差异。
- 仓库公开，反馈先匿名化，示例只用合成数据。检查整个待推送范围，排除真实数据、个人截图、凭据、证书和本机路径。不改历史验收文档、标签和归档，不提交一次性转换脚本。
- **推送开发分支、合入 `main`、修改版本号或构建号、替换正式 App、发布标签或 Release、部署网站分别授权。** 不重复询问已获准的事项。安装前备份原应用，检查版本、签名和存储兼容性。安装后核对实际路径和启动结果。
- 将影响后续工作的决定、未解决问题和已否决方案及原因记入 [交接](docs/HANDOFF.md)。不把阶段进度、设备限制和测试计数固化到本文件。交付时先说用户能看到的结果，再说明证据、未测项和仍需决策的风险。
