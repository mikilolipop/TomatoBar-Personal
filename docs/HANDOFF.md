# HANDOFF.md

**易变层** —— 每次会话结束时更新。稳定约定见 [`../AGENTS.md`](../AGENTS.md)，Git 工作流见 [`GIT_WORKFLOW.md`](GIT_WORKFLOW.md)，问题清单见 [`BACKLOG.md`](BACKLOG.md)。

## 2026-12-17 · QA18 计时交互与任务统计

- 主窗与菜单栏共用短时停止确认。参考录屏中约 36 秒时只有放弃、取消，另一次超过一分钟有提前完成。以 60 秒有效专注作为本版界线，未确认参考应用的精确阈值。打开面板时固定选项，避免按钮在点击中移动。左侧打勾仍可直接记录短专注。
- 暂停和继续移到左上角，耳机菜单提供按轮选择的本地白噪声和棕噪声，默认无声。恢复或切换窗口不创建第二条音轨。休息返回只允许回到发起休息且未被编辑的本地完成记录，续时排除休息空档。缺少原快照时进入下一轮准备页。独立休息不继承旧轮时长，重载后清理临时关联。
- 调整标尺、四圈表盘、极简切换、完成和休息动画、任务选择面板、任务轨迹、热力图及分类图例。无目标任务只标出有无活动，不推算完成百分比。
- 隔离实测短专注暂停、两项停止确认、取消、极简切换、两种背景音选择、自然到点、休息返回后续时剩四分钟、三项停止确认和仅放弃续时，统计保留一条一分钟记录。修复旧时长串入独立休息的失败用例后，用相同程序的独立重签包验证 215 分钟草稿、休息、开始下一轮、任务面板和放弃，草稿保留且无新增记录。声音仅验证选项状态及样本，未测实际输出品质。
- 领域 1253、桥接 737、存储 21、合成启动 8 和授权生命周期检查通过。网络和外部宏进程受限，按前次离线方法用锁定依赖和进程内宏完成双架构编译链接与临时验签。交付包为 arm64 独立沙盒，禁用登录启动和正式 URL 注册。未替换正式版、合入主线或发布。

## 2026-12-17 · 静默续时与停止确认（隔离版）

- 本地倒计时到点先记录，原位显示超时。点加号按已用时长进入下一个五分钟整点，保留原记录 ID 和轮数。减回或放弃续时保留已完成部分。休眠、重启或时钟异常后不追计空档。独立柔性倒计时入口已移除，旧版顺延按有效检查点恢复。保留正计时、显式自动休息与一次性助手权限边界。
- 主窗口与菜单栏共用停止面板。确认期间维持原暂停或运行状态，取消不改变状态。放弃回到本轮草稿，提前完成沿用已有保存规则。到点优先于未处理的放弃或提前完成，避免清掉完成页。桌宠原生确认保留冻结逻辑，放弃后也恢复草稿。运行中改任务不重启计时。续时中保护原记录，拒绝悬空的续时引用。
- 领域 1246、桥接 729、存储 21、合成启动 8、离线 MCP 6 和授权生命周期通过。QA17 实测暂停、取消、继续、放弃后统计为零，另一次提前完成仅新增一条 11 秒记录，默认 25 分钟未变。参考应用已确认停止面板三选项与放弃返回待机，未验证其独立暂停路径。
- 原始构建脚本受依赖网络、SwiftPM 沙盒限制。临时工程用锁定版本的本机依赖对象与进程内 SwiftUI 宏，跳过登录辅助复制，Xcode Release 双架构编译链接及严格临时验签通过。独立 arm64 QA17 测试包不注册正式 URL 和登录启动，使用独立沙盒。未做正式签名、真实睡眠、旧版往返写入或 Intel 实机测试。不要用旧版打开正在续时的新状态，旧版不能识别续时引用。发布前需复核跨版本存储兼容性。
- 本轮只交付隔离版。未替换正式 App、合并主线或发版。

## 2026-12-16 · 开发指南与分支定位

- 开工先核对目标目录和提交。像素工作台的实现位于 `feat/pixel-task-workspace`，本次核对的代码基线为 `9a696a5`。早期桥接分支缺少工作台文件和部分测试脚本。后续按目标分支重新验证。
- 已将开发指南改为按改动范围选测试。否决默认运行 `dev-run.sh` 做 UI 验收（会接触正式容器）、全量暂存（可能夹带无关文件）和凭历史测试数判断通过（分支覆盖不同）。
- 本次只更新文档。安装、主线合并、发布各自独立，不能由开发分支上的提交推断其余状态。此前交接描述的是对应提交时的状态。

最新交接：2026-12-16 · **共用专注圆盘和像素工作台**

- 在独立的 `feat/pixel-task-workspace` 上继续开发。今天页的标尺、沉浸视图、菜单栏和本机快捷键共享 TBTimer 的本轮草稿。表盘每圈 60 分钟，允许 1–240 分钟，正计时单独选择。开局消费草稿，默认偏好及助手限额不变。独立休息可返回原草稿，自动衔接只在本轮显式勾选且自然结束、保存成功时生效。
- 任务主体打开详情，另行选为本轮任务。日期可精确到分钟，关闭前保护草稿。完成页按月，标签显示待办数，统计和记录并排换位。年统计按天分桶，日图不猜测仅时长补录的时间。计划、项目和助手提案移入更多菜单。设置可导出记录 JSON，导入限于已有提案协议。
- 应用隐藏和本地网站遮罩默认关闭。扩展需用户自行在 Chrome 或 Edge 加载，只对选定域名工作，不拦截网络或声音。关闭进程后状态会过期。已否决读取浏览历史、自动安装扩展、修改系统网络、把助手一次性授权延伸到新一轮。
- 本地合成数据通过领域 1247、桥接 714、存储 21、启动 8、离线 MCP 6 项，授权生命周期检查通过。隔离 arm64 预览包使用锁定依赖，关闭登录启动，单独标识与目录。真机验证拖动回写、跨小时加减、独立休息返回、开始暂停继续和放弃、跨年翻页与草稿确认、导航、快捷键设置。随后统一圆盘和运行卡片的小时显示并补桥接测试。
- 未在真实浏览器安装扩展，未验证应用隐藏、系统菜单栏内拖动、跨休眠或跨版本正式迁移。下一步在隔离环境继续验证这些场景。勿让旧版读写新版的运行中状态。未合并主线，未替换正式版。

最新交接：2026-12-16 · **主窗口底部专注卡**

- 仅在 `feat/pixel-task-workspace` 开发。待机时点左上角选择、清除或新建任务，也可填写自由专注名称和标签。点开始进入展开视图，计时回到空闲且无存储错误时收起。保留像素资源、原有配色和运行中的计时操作。
- 结束时间随分钟更新。中心标记固定，向左拖增加时长，向右拖到零启动正计时模式，最长 240 分钟。点刻度可选预设和柔性顺延。仅本轮生效，其他入口和默认偏好仍限制在 180 分钟。超过 180 分钟的长轮次可以缩短，回到常规范围后沿用原来的调时限制。
- 本地隔离通过领域 1225 项、真实 TBTimer 桥接 704 项。使用锁定依赖和 Xcode 进程内宏。独立 arm64 预览实测选择与清除任务、25 分钟左拖至 30、右拖至正计时、预设、启动和确认放弃，返回后默认时长不变且没有新增记录。离屏原生控件测试覆盖两端，未实等四小时。亮暗预览只用合成数据。
- 已否决在卡面并排放入多个模式选择器、将拖动结果写回偏好、同步放宽助手时长上限。下一步确认开发分支 CI，发布前保留上一轮跨版本与睡眠验证项。

最新交接：2026-12-15 · **像素工作台与 W2 计时、统计整合**

- 在 `feat/pixel-task-workspace` 的 `075734b` 上接入已核对的 W2 源码（`0d7584f`）及其前置存储、授权与草稿保护。没有引入旧分支提交历史、发版号、站点或归档。上一条交接的 W2 待整合项已解决。维持独立开发分支。
- 新增正计时及倒计时调时共用单调时钟校验，时钟异常停在最后可信采样。展开专注视图点表盘可隐藏操作栏，暂停、到点或错误时控件可见。本轮 ±5 分钟不改偏好，限制 1–180 分钟且剩余须大于零。禁止对助手授权轮次、正计时、顺延中或休息调时。按天、记录和任务总时长显示对齐汇总后舍入；图形仍使用原始秒数。
- 本地隔离通过领域 1216 项、真实 TBTimer 桥接 698 项、存储一致性 21 项、启动事件 8 项、离线 MCP 6 项。授权生命周期和新旧进程并发回归通过，演示窗口以临时合成数据编译通过。沙盒内的界面编译使用 Xcode 进程内宏及锁定版本的依赖。独立 arm64 预览版关闭登录启动，使用独立标识和存储目录；实测调时、暂停、恢复、点按表盘、自然到点和提醒。两段合计 60 秒，任务、首页、统计及记录一致，仅保存一次。
- 已否决直接发布整份历史、让调时覆盖默认值、重新开启已到点轮次、把墙钟异常作为有效时长。下一步在发版决策前单独验证真实睡眠唤醒、跨版本共享边界和外部助手客户端。不得使用正式数据做回归。

最新交接：2026-12-15 · **像素任务工作台开发分支**

- 当前分支 `feat/pixel-task-workspace` 从 `167e475` 开发，独立验证，不合并主线。保留 Garden 像素画、桌宠和无声提醒。主窗口可折叠侧栏切换今天、计划、完成、项目、标签、统计和记录，底部专注区支持任务选择、自由专注、调时和展开。右侧展示按日活动、累计次数与连续天数，记录可检索、补录和按开始日分组。
- `TaskPlanning.swift`、`TaskWorkspace.swift` 分管计划与界面。旧任务缺少 plan 时取默认值。可设置备注、优先级、置顶、累计目标、开始日、截止日及每天或每周重复。仅本地任务手动完成后生成下一项，重新打开再完成不会重复生成。新增不限时正计时，继续沿用分段、暂停和恢复机制。自动休息默认关闭，仅适用于成功保存的本地完成轮次。
- 已否决替换像素素材、以累计目标代替单轮时长、到点自动勾任务及助手授权自动续开休息。不要让旧版和新版共用数据目录，旧版无法识别运行中的正计时。此基线未纳入其他计时校正分支，合入前应单独对比。
- 本机隔离检查覆盖领域、真实 TBTimer 桥接与合成启动事件。因嵌套沙盒限制，桥接在本机复用锁定版本依赖并使用 Xcode 进程内宏，原生视图以合成数据离屏渲染。后续核对 GitHub Actions 全量构建结果，并在独立签名 QA 容器验证真实菜单栏、窗口缩放、跨休眠与提醒交互。未安装正式版，未使用真实记录。

最新交接：2026-12-09，by Dot · **ChatGPT 本机专注桥接主题分支**
- 在 `feat/chatgpt-focus-control` 上加入三项缩限本机工具：启动一次固定倒计时、读取该配对的轮次状态、正常结束后补记明确反馈。不更改默认时长、不接管繁忙状态、不替用户勾任务；计时及反馈默认不进入 Muse 导出。见 [ChatGPT 本机专注](ChatGPT本机专注.md)。
- 启用时仅授权专用本机目录，配对默认关闭且仅在当前进程生效，最长 8 小时。已否决公网服务、使用现有 URL scheme、直接访问原始记录、自动勾任务、默认跨客户端共享和用普通 Chat 冒充本机 MCP。
- 本轮通过 523 项领域检查、599 项真实 TBTimer 隔离桥接检查、8 项合成启动、5 组 stdio 进程检查，以及独立 QA Bundle 双架构构建与严格签名。正式版本、账号配置和真实记录未动；原 ChatGPT/Gemini 提案与 Muse 权限不变。未安装到实际 ChatGPT 账号，需按支持的本地线程另行验收。前一阶段的 Muse R4/R5 仍是独立发版检查。

最新交接：2026-12-09，by Dot · **ChatGPT / Gemini 助手提案主题分支**
- 在 `feat/chatgpt-gemini-bridge` 上延续已确认的 Muse 基线。新增独立的手动粘贴/选文件、逐条确认，以及来源限定的最小任务快照和回执；入口不需要开放网络或启用 Muse。
- 本地 stdio 包只生成任务、补录和反思草案。普通 Mac 会话不假定拥有本地插件权限；拒绝公开服务器、自动应用、自动读取工作目录、跨来源复用数据和复用计时 URL。见 [助手提案桥接](助手提案桥接.md)。
- 本轮通过 523 项领域检查、567 项隔离桥接检查、8 项启动合成检查、3 组真实 stdio 协议测试；独立 QA Bundle 的 arm64/x86_64 构建和 strict codesign 通过。
- 本机未安装插件、未联网部署、未升级正式版，未接触真实记录。不使用本次扩展替代此前发版前 R4/R5 复审。旧版数据兼容边界见使用说明。

最新交接：2026-12-09，by Dot · **Phase 4 确认过期收尾**
- 保留提交前最后一次时效校验；已展示预览若在确认流程中过期，只关闭预览和提示，不写入业务账本/回执，也不移走原请求。初次扫描过期入站文件的处理不变。
- 使用可控提交时钟验收仍有效和刚过期两条分支。上一提交的真实 Muse 合成任务双向联动及跨重启目录授权已实测，本次不重复实机流程。R4/R5 的失败状态提示仍待单独复核；不合并、不推送、不发版。

最新交接：2026-12-09，by Dot · **Phase 4 主题分支收口（R1 / R2，仍待独立复审）**
- R1：收件处置先把对象移入桥接专用暂存目录，再复核身份及类型并处置；中断或不匹配的条目可无覆盖地回到队列，不按原路径删除后来投递的同名文件。真实签名应用、云同步目录边界及 Muse 联动还未验收。
- R2：确认与拒绝共用有效时间窗；过期预览不会把操作写入业务账本或生成拒绝回执。
- 本地通过 513 项领域、559 项隔离桥接和 8 项合成启动检查。未动 main、正式应用或真实记录；未发布。R4/R5 的错误提示尾项未纳入本次两项修复。

最后更新：2026-12-07，by Antigravity · **Phase 0.5D V1.6.0（`1.6.0` build `9`）正式发版、官网部署与本机安全安装完成**：
- **升版与四重门禁（`d1cda64`、`856aff0`）**：将 `TomatoBar.xcodeproj/project.pbxproj` 统一升版为 `1.6.0`（build `9`）；运行全部 4 项验证门禁通过：`sh scripts/test.sh`（`405` PASS）、`sh scripts/build.sh`（universal Release `arm64 + x86_64` clean build + `codesign --verify --deep --strict`）、`TOMATOBAR_BUILD_DIR=/tmp/TomatoBar-personal-build sh scripts/test-bridge.sh`（`482` PASS）、`sh scripts/test-launch-context.sh`（`8` PASS）。
- **Tag / 远程 CI / GitHub Release（`v1.6.0`）**：推送 `main`（`856aff0`）与带附注标签 `v1.6.0` 后，GitHub Actions CI（run `47741457712`：`v1.6.0` `4m7s` & `main` `2m45s`）全绿通过；制作去除了开发 profile 的 ad-hoc 重签公开包（分别经 unzip 与只读挂载 DMG + 严格验签核验）并发布 [V1.6.0 Release](https://github.com/mikilolipop/TomatoBar-Personal/releases/tag/v1.6.0)（latest）：
  - `TomatoBarPersonal-1.6.0.dmg`：`7,323,239` 字节，SHA-256 `b60dacb20940874c4f60cd680bacc29c71fedfba14b658f2ed10f348ddbb892c`
  - `TomatoBarPersonal-1.6.0.zip`：`6,635,349` 字节，SHA-256 `821dc262bce8b56dea0cfc088d4594051f7859b6f4491a65aa7318169f86bbd1`
- **文档与官网（`gh-pages`）**：新增 [`V1.6.0更新说明.md`](V1.6.0更新说明.md)，更新 `README.md`、`AGENTS.md` 与 `site/index.html`，执行 `scripts/deploy-site.sh` 发布至 `gh-pages`（Pages build `621e74d`，线上实测已更新为 `V1.6.0` / `v1.6.0`）。
- **本机覆盖安装与真实数据保护**：先将原 `/Applications/TomatoBar Personal.app`（`3.11.0 (8)`）完整备份至 `~/Backups/TomatoBarPersonal-Phase0.5D-pre-1.6.0-20261207/TomatoBar Personal 3.11.0-build8.app` 并通过严格验签；随后替换为 `1.6.0 (9)`（`x86_64 arm64`，可执行文件 SHA-256 `e824644ca546e37120c1b1c15655a38abd6b3a52e5c50ebba3915edce6e9395e`、`Assets.car` SHA-256 `8078345efd7331fbc24236a338024fa350142d8b87d482a44b989263181b29e0`），`codesign --verify --deep --strict` 通过并已启动唯一运行实例（PID `8421`，无崩溃报告）；安装前后真实 `sessions.json` `stat` 恒为 `40,026` 字节、mtime 维持 `Dec 6 16:20:09 2026`，未改动真实学习数据。
- **仍留待人工实机确认的硬件/系统边界**：本机当前仅连接 1 块内置 Retina 屏（`2560×1664`），因此物理外接多显示器热插拔未实测；物理注销/重登 `LaunchAtLogin` 自启、以及实时点击状态栏 `.transient` Popover / `.intervals` 键盘输入 / 原生 `.alert` 弹窗待您在日常使用中顺手点开复核。

历史更新：2026-12-06，by Antigravity · **Phase 0.5C 原生深色模式「暖炭纸感」（已批准并通过 Fast-forward 合入 `main`）**：
- **分支与版本边界**：基于 `main`（`dfc505e`）在独立分支 `feat/dark-mode` 分模块提交（`12b9c74` 令牌与外观模型、`885a96e` 全界面原生深色适配、`88d0d3b` 外观/动态颜色/WCAG 回归测试、`7effeac` 交接记录），经用户视觉确认后通过 `--ff-only` 合入 `main` 并推送 `origin/main`，远程 CI 通过后已清理 `feat/dark-mode` 分支与临时预览/QA15 缓存；版本号保持 `3.11.0 (8)` 与 `TomatoBar.xcodeproj/project.pbxproj` 未改，`/Applications/TomatoBar Personal.app` 与真实容器 `sessions.json` 未触碰。
- **外观模型与动态语义令牌（`State.swift`、`FocusCharts.swift`、`App.swift`）**：
  - `AppAppearance` 纯值枚举（`.system` 跟随系统 / `.light` 浅色 / `.dark` 深色，默认 `.system`，持久化至 `UserDefaults` `appAppearance`，不改 `sessions.json`）；
  - `TBStatusItem` 在冷启动早期应用 `NSApp.appearance` 并差量监听 `UserDefaults.didChangeNotification`（过滤 `eventName` 等无关写入），同步刷新主窗口动态 `Garden.paperNSColor`、Popover、`TBReminder` 与桌宠悬停微胶囊；
  - `Garden` 全面升级为 `NSColor(name:dynamicProvider:)` 语义动态令牌（浅色逐分量零回归；深色采用「暖炭纸感」`paper #1D1916` / `surface #28221E` / `surfaceMuted #332C27` / `line #463C34` / `ink #F2E9DC` / `muted #B8A896` / `red #EA7C6A` / `redFill #BF4D3C` / `onAccent #FDF8F2` + 8+1 深色分类色），扩展双模式 WCAG 对比度函数与 `FocusChart` 深色日色块/周柱/月热力 L0–L5 适配。
- **全界面覆盖与保护（`MainWindow.swift`、`View.swift`、`Notifications.swift`、`TomyDesktopPet.swift`）**：
  - 移除全部 4 处 `.preferredColorScheme(.light)` 与硬编码 `.foregroundColor(.red)`，根视图 `.accentColor(Garden.redFill)`，拆离 5 处红底浅字为 `Garden.onAccent` + `Garden.redFill`，修复 `RecordEditor` 原生菜单色块深色描边与重建；保留 `Assets.xcassets/AccentColor.colorset`（`systemRedColor`）与原生分段控件现有高亮色；
  - 在 `MainSettings` 与 Popover `settingsRouteView` 同步新增「外观」三档分段切换；
  - `TomyHoverCapsuleView` 改用 `Garden.hoverCapsuleSurface`（浅色 `paper@0.95` / 深色 `darkPaper@0.96`，即使纯白壁纸下仍满足 WCAG AA）；严格保留 `TomyDesktopPet.swift:166` `.high` 插值及桌宠全部素材/动画/交互逻辑。
- **验证与独立审查**：
  - 4 项验证门禁全绿：`sh scripts/test.sh`（`405` PASS）、`sh scripts/build.sh`（universal Release + `codesign --verify --deep --strict` PASS）、`TOMATOBAR_BUILD_DIR=/tmp/TomatoBar-personal-build sh scripts/test-bridge.sh`（`482` PASS，含动态 `NSColor` 与 133 项深色 WCAG AA 回归断言）、`sh scripts/test-launch-context.sh`（`8` PASS）；
  - 隔离 QA15（`com.dilyar.TomatoBarPersonal.QA15`）完成真机编译原生 AppKit/SwiftUI 2x Retina 截屏（覆盖全 7 大界面浅/深模式 + `MainSettings`）、实渲染像素对比度抽检（`0` 浅色渗漏、`ink/paper 14.52:1`、`red/surface 5.67:1`、纯白壁纸下深色胶囊 `13.12:1`），以及实机冷启动、三档切换、重启持久化与跟随 macOS 系统深色/浅色自动联动验收；
  - 独立 `verifier`（`Gemini 4 Neon (XHigh)`）完成完整 diff 审查、四重门禁复跑与全部原生截图目视检查并给出 `APPROVE`。
- **已知观察与 Phase 0.5D 最终验收清单**：
  - 非阻塞观察：`MainSettings` / Popover 设置页的原生 `NSSegmentedControl` 保留 `AccentColor.colorset` 现有高亮色；`View.swift:1165` `CategoryMenuButton.updateNSView` 每次刷新新建 `NSMenu`（非阻塞）。
  - **Phase 0.5D 最终验收清单（留待发布前实机核验）**：
    1. 实时 Popover 交互（状态栏点击打开实时 Popover、四路由交互及 `.intervals` 前台键盘输入）；
    2. 原生系统弹窗（`.alert` 确认框与原生右键菜单浮层在浅/深模式下的实机外观）；
    3. 物理多显示器热插拔（Tomy 桌宠位置恢复与跨屏 Popover 尺寸同步）；
    4. 物理登录项自启实测（`LaunchAtLogin` 实际登录启动静默窗口行为）；
    5. 正式版本覆盖安装测试（待 Phase 0.5D 授权后升版 `1.6.0 (9)`、覆盖安装 `/Applications/TomatoBar Personal.app`、验证容器数据继承与官网/Release 发布）。

历史更新：2026-12-06，by Antigravity · **Phase 0.5B 缺陷修复、体验打磨与 B3 性能优化（已通过合入前全部核验并快进合入 `main`）**：
- **分支与版本边界**：全部修复、优化与合入前核验以独立主题分支 `fix/phase-0.5b` 完成（基于 `main` `b39f400`，经独立复审与隔离 QA 后快进合入 `main` 并清理主题分支）；版本号维持 `3.11.0`（build `8` / V1.5.0）未升版，`/Applications/TomatoBar Personal.app` 与真实容器数据均未改动；Phase 0.5C 深色模式待用户视觉设计确认后启动。
- **B1 可靠性与数据一致性（6 项）**：
  - `B1-1`（`State.swift`、`Timer.swift`）：修复 `.work` 中途切换任务后完成/删除新任务导致 `seriesTodoID` 残留旧任务的幽灵归属，并加固 `startWork` 回退过滤与手动/空名自由专注隔离；
  - `B1-2`（`Timer.swift`）：`editRecord` / `deleteRecord` 写盘成功后先清 `storageError = nil` 再同步 `history.update(...)`，解除恢复后的主窗口锁定；
  - `B1-3`（`MainWindow.swift`）：`NewProjectSheet` / `EditProjectSheet` 改用多标签 `ProjectFormSheet` 编辑（保留全部已有标签与自定义输入）；
  - `B1-4`（`State.swift`、`MainWindow.swift`、`View.swift`）：按风险分级确认删除大任务/待办/批量清理，提示子任务解绑或记录保留语义；
  - `B1-5`（`Timer.swift`、`Notifications.swift`、`MainWindow.swift`、`View.swift`）：`storageError != nil` 时拦截 `setEventName` 并统一主窗口/悬浮窗输入禁用态；`TBReminder` 订阅 `$state` + `$storageError` 动态 `layoutSubtreeIfNeeded()` / `setContentSize()` 防错误栏裁切；
  - `B1-6`（`Log.swift`）：`FocusStore.load()` 原子写入 `sessions.pre-v1.1.json` 并在备份失败时不阻断加载，同时由引用盒 `BackupGuard`（`pendingLegacyBackup`）在 `save(_:)` 前强制兜底写入并校验非空非目录备份，未建好有效备份前拒绝覆盖唯一原始 pre-v1.1 `sessions.json`（现代 v1.1+ 库零额外 I/O）。
- **B2 体验、桌面宠与视觉修复（8 项）**：
  - `B2-1`（`App.swift`、`View.swift`）：切换 Popover 路由时重测 `fittingSize` 并按屏幕可用高度裁剪，超限时启用 `ScrollView` 回退；
  - `B2-2` & `B2-6`（`View.swift`、`MainWindow.swift`）：主窗口复用原生预设时长菜单与 `NSPopUpButton` 菜单缓存；Popover 设置页补齐与主窗口对齐（长休息/每组/桌面伴侣尺寸/锁定穿透/彩蛋）；
  - `B2-3`（`State.swift`、`Timer.swift`）：新增可向后兼容解码的 `FocusRestKind`（`.short` / `.long`），长休息在状态栏显示 `BarIconLongRest`（保留彩蛋与中途改设置稳定语义）；
  - `B2-4`（`TomyPetModel.swift`）：关闭动画或开启「减少动态效果」时，取消专注的静态 `.sad` 帧通过单次唤醒在 `1.8s` 后自动回到 `.idle`；
  - `B2-5`（`TomyPetModel.swift`、`TomyDesktopPet.swift`）：外接显示器断开时仅做瞬时屏幕钳位，不覆写持久化坐标，重连后自动恢复原位；
  - `B2-7`（`MainWindow.swift`）：去除项目表单重复 `.cancelAction` 快捷键并对齐删除确认注释；
  - `B2-8`（`FocusCharts.swift`）：基于 WCAG 相对亮度为分类色块自动选择 `Garden.ink` 或 `Garden.paper` 高对比前景文字。
- **B3 实测性能与能耗优化（4 项已实施）**（Release `-O`，100 / 1,000 / 10,000 合成 90 天数据）：
  - 单次解码检测 pre-v1.1 缺 `tags` 记录（`LegacyDecodeTracker`，`State.swift` / `Log.swift`）：消除冷启动 `JSONSerialization` 二次解析，`FocusStore.load()` 10k 耗时 `96.98 → 55.97 ms`（`-42.3%`），进程 RSS `48.84 → 37.55 MB`（`-11.29 MB`）；
  - 仅在活跃未暂停计时期间运行 `1Hz` 定时器（`tolerance = 0.1`）并监听 `.NSCalendarDayChanged` / `.NSSystemTimeZoneDidChange` / 唤醒刷新（`Timer.swift` / `App.swift`）：空闲与暂停期唤醒从 `3,600/hr → 0/hr`；
  - `FocusHistory` 缓存 `todayTotals(at:)`（10k 缓存命中 `11.23 → 0.00065 ms`）+ Popover 懒挂载与关闭释放（`App.swift` / `View.swift`）：关闭后每秒重算 `+5 evals → +0 evals`；
  - 主窗口 `let rows = visibleRecords` 去重（3x→1x）+ `RecordRowView` 悬停隔离 + `summaries` 缓存上限 `2 → 16`（10k 10 次分类切换 `34.90 → 1.10 ms`，`-96.9%`）+ `Analytics.swift` 先判时段再折叠 Unicode 标签（10k 月过滤 `4.66 → 0.50 ms`，`-89.3%`）。
- **独立复审修复（`bc02f36`）**：增加 `PopoverSizingContext` 弹窗/编辑器状态联动与 `popoverShouldClose(_:)` 保护（防止 `.transient` Popover 关闭销毁未完成 `.alert` / `RecordEditor`），修正 `TimerCard.isPrimaryActionDisabled` 在 `.restFinished` 保持「查看提醒」可用并对齐 `ReminderView` 禁用态，补齐时区/唤醒刷新、`adaptiveScrollContainer` `.fixedSize`、自由输入视觉禁用态及清理死标志 `isProgrammaticMove`。
- **已否决/本阶段明确不做方案（B3）**：
  - 不去除 `.prettyPrinted` 也不重写 `FocusStore`（10k 写盘 `58.3` vs `58.9 ms` 零收益且破坏可读性/原子保护）；
  - 不改 `FocusCharts` `VStack -> LazyVStack`（仅单日数据）；
  - 不触碰 `TomyDesktopPet.swift:166` `.high` 插值；
  - 不删 5 处历史桌宠预览目录（0 B 进包、0 MB 运行内存）；
  - 本阶段不改 `Assets.xcassets` 图片素材（`PixelPlant`/大分辨率 PNG 留待视觉专项评估）。
- **合入前 3 项专项核验与补强（`04a412d`、`ee51b56` + QA14）**：
  - **Check 1（`04a412d` — B1-6 遗留备份全生命周期守护）**：修复备份失败后下一次 `save()` 直接覆写唯一原版 pre-v1.1 `sessions.json` 的漏洞；可读旧库在只读目录/目录占位等场景下仍可正常加载，但任何 `save()` 写盘前必先原子创建并校验非空常规文件 `sessions.pre-v1.1.json`（目录占位与 0 字节残余均不采信），失败即抛错保底原文件；恢复可写后 `retryStorage()` / `editRecord()` 先落备份再落新格式。
  - **Check 2（`ee51b56` — 停用空闲 1Hz 后 5 大日历与缓存边界）**：`TBTimer` 新增监听 `.NSSystemClockDidChange`（空闲刷新 `now`、运行态立即 `tick()`），`.NSSystemTimeZoneDidChange` 先调用 `NSTimeZone.resetSystemTimeZone()`；`FocusHistory.updateCalendar(at:calendar:)` 返回变更布尔并在日/历法变更时立即清 `todayCache`、切时区时清 `summaries`；`TBTimer.refreshCalendarIfNeeded(at:calendar:)` 在 `calendarChanged` 为真时无条件发布 `@Published now`（修复同一瞬间跨午夜切时区未发布的盲区）。实测覆盖空闲跨午夜、正反向改表、同瞬间 `UTC→UTC+9` 时区切换、真实系统时钟通知、记录编辑/删除即时失效、暂停睡眠唤醒后继续（不计入睡眠/暂停时长）。
  - **Check 3（隔离 QA14 实机交互验收，`cua-driver` 全程绑定 QA14 PID）**：在独立容器 `com.dilyar.TomatoBarPersonal.QA14` 中全部通过：主窗口 `TimerCard` 与 Popover 预设时长菜单及自定义 `30 分钟` 保存、`EditProjectSheet` 3 标签保留与单「取消」按钮、分级删除确认（0 秒待办免弹窗直接删 / 有历史待办·大任务·清空已完成弹窗确认保留历史）、Popover 点击/路由切换/`.records` 滚动/`gentleAnimations` 开关切换、以及置顶提醒窗 `「番茄钟 · 时间到了」` 启动展示与「跳过休息」关闭。**延后至 Phase 0.5D**：物理多屏热插拔、物理登录项自启实测、以及 Popover `.intervals` 前台键盘输入。
- **验证与验收边界**：全部 4 项闸门在 `fix/phase-0.5b`（`ee51b56`）实测通过：`sh scripts/test.sh`（`400` 项领域检查）、`sh scripts/build.sh`（universal Release `arm64 + x86_64` clean build + `codesign --verify --deep --strict`）、`TOMATOBAR_BUILD_DIR=/tmp/TomatoBar-personal-build sh scripts/test-bridge.sh`（`340` 项真实 `TBTimer`/AppKit 桥接检查，隔离 QA13 临时目录）、`sh scripts/test-launch-context.sh`（`8` 项合成启动检查）；`verifier`（`bc02f36`）与 `verifier-2`（`ee51b56`）均给出 `APPROVE`。

历史更新：2026-12-06，by Antigravity · **Phase 0.5A 迁移至干净目录 `~/Developer/TomatoBar` 并建立 `main` 个人主线**：
- **离线备份与安全边界**：先在 `~/Backups/TomatoBarPersonal-Phase0.5A-20261206/` 完成四重冷备与 SHA-256 自检（完整 Git bundle + `.git` 快照 + 76 个未跟踪 `docs/` 文件归档 + 真实容器 `TomatoBarPersonal-AppSupport` 与 plist + `/Applications/TomatoBar Personal.app` 3.11.0-b8 备份），并经 `/tmp/verify-restore-05a` 恢复演练通过；原目录 `~/Developer/番茄钟项目/TomatoBar`、5 处历史桌宠预览目录、正式安装 App 与真实 `sessions.json` 均保持未改动。
- **干净本地仓库与 `main` 主线**：由已验证的 Git bundle 原生克隆至 `~/Developer/TomatoBar`（0 处 `com.apple.fileprovider.fpfs#P` 属性，脱离 Google Drive 实时同步），对齐 `origin` / `upstream` 与 34 个 Tag；在 `main` 上以 `git merge --ff-only feature/personal-focus` 快进合入 `0e73840`，版本号维持 `3.11.0`（build `8` / V1.5.0）未提前升版。
- **分模块适配提交（4 个独立提交）**：
  - CI：`.github/workflows/main.yml` 移除 `branches-ignore: [main]`，改由 `main`、分支、`v*` 与 `pull_request` 触发纯验证流水线（不创建或修改 Release）；
  - 忽略规则：根 `.gitignore` 补全构建产物、真实 `sessions.json`（保留 `!demo/sessions.json`）、凭证/环境文件及临时 QA 媒体，并保留 `docs/pet_designs/` 与 `docs/desktop-pet-vnext/assets/`（补 `!*.gif`）；
  - 官网：`site/script.js` 将 `[data-release-version]` 刷新移入 `if (packages.dmg && packages.zip)` 门控块防版本号与安装包错配，`site/index.html` 页脚 `LICENSE` 链接改为 `blob/main/LICENSE`（未部署 `gh-pages`）；
  - 文档：新建 [`GIT_WORKFLOW.md`](GIT_WORKFLOW.md)，并对齐更新 `README.md`、`AGENTS.md`、`CLAUDE.md`、`HANDOFF.md`、`BACKLOG.md`（未改 `V1.x` 历史文档）。

历史更新：2026-11-20，by Antigravity · **悬浮窗瘦身重构、全端去 AI 冗余文案、大任务完成态与 7 项交互升级**：
- **领域与桥接（`State.swift`、`Timer.swift`、`TomyDesktopPet.swift`）**：
  - `FocusProject` 新增 `isCompleted` / `completedAt` 并兼容解码旧 `isArchived`（同时双向写出兼容字段）；`toggleProjectCompleted(id:at:)` 无损隐藏已完成大任务下子任务（不改写子任务自身勾选态、保留运行中 `activeTodoID`），恢复时原样复原；`pendingTodos`/`currentTodo`/`selectCurrentTodo` 均过滤已完成大任务子任务。
  - 修复自由专注 `startWork()` 未解析输入框 `#标签` 的问题（与 `draftTags` 合并去重，行内首标签可作为主统计分类）；解除/完成/删除当前任务或完成所属大任务时自动清理残留 `eventName`（手动改名继续保留）；新增 `relocateTodo(id:toProject:before:)` 与 `clearCompletedLooseTodos()`；桌宠右键任务列表同步改用 `pendingTodos`。
- **图 1 悬浮窗（`View.swift`）**：移除常驻三段 Tab 栏与展开撑高区，改为 `PopoverRoute` 二级页导航（`.focus` / `.records` / `.intervals` / `.settings`，宽 `340pt`，失活自动回到 `.focus`）；合并顶部输入与「接下来」（单行自由输入内嵌标签按钮、去掉重复选任务按钮，「接下来」自动排除顶部当前任务并折叠快速添加框）；`开始专注` 旁新增 `N分钟 ⌄` 快捷预设菜单（`15/25/35/45/60` + `自定义时长…`）；「最近记录」压成紧凑双行去除大留白，移走 `打开记录文件夹` 至设置页。
- **图 2 主窗口与图表（`MainWindow.swift`、`FocusCharts.swift`、`Notifications.swift`）**：
  - 全面清理图 2 红框 3 处及全 App 弹窗/设置/编辑器/占位符/菜单的 AI 解释文案，保留「让专注，慢慢生长」与「每一段投入，都有迹可循」；
  - 大任务卡片顶栏右侧（`…` 前）增加完成圆圈 `○`，统一以「已完成大任务 (N)」取代「归档」；独立待办增加可折叠「已完成 (N)」与一键「清空」，修复已完成项误导点击态；支持跨大任务/独立待办拖拽迁入/迁出并持久化折叠状态；点 `…` → `添加子任务` 自动聚焦联机输入框；「历史」页改用最新在前排序；日视图「专注足迹」色块内直接展示图标、分类名与时长。
- **验证边界**：`scripts/test.sh`（346 项领域检查，含旧 `isArchived` 兼容、无损大任务完成、跨组迁移、清空已完成独立待办）、`scripts/build.sh`（universal Release `arm64 + x86_64` clean build + 严格签名）、`scripts/test-bridge.sh`（211 项真实 `TBTimer` 桥接检查，含自由专注 `#标签` 解析、残留 `eventName` 清空、`toggleProjectCompleted`、`relocateTodo`）、`scripts/test-launch-context.sh`（8 项合成启动检查）全部通过；已通过 `scripts/dev-run.sh` 启动 `/tmp` 开发版待用户目视验收（`/Applications` 正式版及用户真实 `sessions.json` 未受修改；受本机无录屏权限与 `.transient` NSPopover 限制，真实 SwiftUI 布局与跨组拖拽手感待实机交互核验）。

历史更新：2026-11-19，by Antigravity · **专注打磨 macOS 版本**：按用户决定下线并移除全部 Windows 版工程（`TomatoBar-Desktop/`、`.github/workflows/windows-build.yml`）、官网与 `v3.11.0` Release 中的 Windows 下载入口与 `.exe` 附件，重新核验网页端全视口并发布至 `gh-pages`。
- **公开下载包与 GitHub Release（tag `v3.11.0`）**：已从 `v3.11.0` Release 移除 Windows `.exe` 附件及文案并同步释放，当前仅保留 macOS 双架构 DMG（`6,871,572` 字节，SHA-256 `c8a60bd6be2646a98799730ff26311b880d75989cf0413451ab77b402e9f105c`）与 ZIP（`6,264,991` 字节，SHA-256 `04ed2adbbfcfadaaf65bb205058ac6cef198f4716dccb862abaa4cf42686d14b`），更新说明见 [`V1.5.0更新说明.md`](V1.5.0更新说明.md)。

历史更新：2026-11-18，by Antigravity · **V1.5.0（3.11.0 / build 8）**：发布新版 GitHub Release、更新 `/Applications` 正式版并同步更新 README 与 GitHub Pages 官网桌宠互动展示：
- **版本与正式安装（2026-11-18 16:55，用户确认 A+B）**：`TomatoBar.xcodeproj` 升至 `3.11.0` / build `8`；运行全部验证闸门（`332` 领域 + `200` 桥接 + `8` 合成启动）与 universal Release 构建严格签名通过后，优雅退出旧实例并经 `ditto` 替换更新 `/Applications/TomatoBar Personal.app`（可执行文件 SHA-256 `062e80e8a47e984cbc2e1ee841e8983cefb10a64b84cffc4a340c3e806eb0ee0`、`Assets.car` SHA-256 `8078345efd7331fbc24236a338024fa350142d8b87d482a44b989263181b29e0`），`codesign --verify --deep --strict` 通过，唯一运行实例 PID `1309`，无崩溃报告；`sessions.json`（受 TCC 保护仅读 `stat`）大小恒为 `38398` 字节（mtime 维持退出时刻 `Nov 18 16:55:21 2026`）。
- **文档与官网（`site/` + `gh-pages`）**：更新 `README.md` 与 `AGENTS.md` 版本/模块映射；`site/assets/` 导出 `tomy-atlas-2x.webp`（无损）与 `tomy-atlas-1x.png`，`site/` 新增「桌面伴侣 · 番茄仔 Tomy」互动展区（支持 6 态切换、点击招手、待机 `18–175pt` 四向眼神跟随、`content-visibility: auto` + 离屏/标签页隐藏暂停渲染、WCAG 2.2.2 暂停键及 `prefers-reduced-motion` 兼容），经 Chrome 四视口零溢出零报错核验及 `scripts/deploy-site.sh` 发布上线。

历史更新：2026-11-18，by Antigravity · 番茄仔 Tomy v11 对齐 Codex 级精细动画与物理微交互升级 + Code Review #1–#4 修复并重装正式版：
- **美术与 `@2x` 8×9 图集（72 帧完整重建）**：`TomatoBar/Assets.xcassets/TomyAtlas.imageset` 升级为 `8 列 × 9 行`（`@1x` `768×936` / `@2x` `1536×1872`，单格 `96×104` / `192×208`，`edge_a == 0` 零裁边）；新增第 9 行 `.react`（空闲半眨/全眨、`18–175pt` 四向眼神跟随 `left`/`right`/`upLeft`/`upRight`、悬停微惊叹下蹲+轻跳）。其余 8 行全面补齐 8 帧连续过渡：`Idle` 接地呼吸+90°滞后叶冠摆动（`feet_y1={92}` 跨度 `0px`）、`Work` 6 相脆敲+屏幕呼吸微光+轻点头+半/全眨眼、`Paused` 睡眠呼吸+错落飘升淡出 `zZz`、`Rest` 连续升腾热气+5 段端杯轻抿、`Celebrate` 蓄力压扁→凌空星光→落地压扁回弹、`Wave` 肩轴旋转顺滑挥臂并锁定 `:D` 笑脸、`Drag` 8 帧无残影硬切踢腿、`Sad` 叶冠低垂+泪光闪烁。
- **行为引擎、AppKit 宿主与 Code Review 修复**：
  - `TomatoBar/Notifications.swift`：修复 #1 —— `TBReminder` 订阅 `timer.$state`（`RunLoop.main`），当从桌宠/外部路径确认完成退出待确认态且 `storageError == nil` 时自动关闭置顶提醒窗（保留 P27 存储失败不关闭闸门）。
  - `TomatoBar/TomyPetModel.swift`：`TomyAtlasRow` 扩展为 `8×9`；新增 `TomyGlanceDirection`、`TomyPose.tiltDegrees` 与 `isLandingActive`；修复 #3c —— `cursorGlance` 注视期叠加轻柔正弦呼吸微缩（`±0.7%/+1.1%`），不再机械僵直；`TomyPetEngine` 新增 `triggerHoverPerk`（`12.0s` 冷却）及 9 行 8 帧连续/3 段自然眨眼节奏。
  - `TomatoBar/TomyDesktopPet.swift` & `TomatoBar/View.swift`：
    - 修复 #1 配套（Option A）：`confirmAttentionFromClick()` 与右键主操作 `menuPrimaryAction()` 在 `storageError == nil` 时直接按阶段触发 `startRest()` / `startWork()`（与悬停胶囊「点我进入休息/开启下一轮」一致），`workFinished` 右键菜单补全「跳过休息」，存储异常时仍回落唤醒 `TBReminder`。
    - 修复 #2：`applyCancelWorkDecision(confirmedCancel:wasPaused:)` 与 `menuCancelWork()` 记录弹窗前暂停状态，点「继续专注」或按回车安全默认继续原运行态，不再被 `freezeForCancel()` 静默留在暂停态。
    - 修复 #3a/#3b：`reconcilePreferences()` 对 `UserDefaults.didChangeNotification` 按 `(show, size, locked, animations)` 差量过滤，消除 `eventName` 敲字与保存坐标引发的重复重排；新增 `NSWorkspace.screensDidSleepNotification` / `screensDidWakeNotification` 显示器熄屏挂起，常规微动唤醒放宽 `timer.tolerance` 支持系统 Timer Coalescing（仅拖拽倾角与落地弹簧期保持 2ms）。
    - 修复 #4a–#4d：`TomySpriteAtlas.bestCGImage` 显式用 `.ctm: AffineTransform(scale: 2.0)` 锁定 `@2x` 源图；单击待确认延时对齐系统完整 `NSEvent.doubleClickInterval` 且右键/⌃左键取消待触发单击；悬停胶囊先刷新模型并 `layoutSubtreeIfNeeded()` 再定位防首帧微偏；锁定穿透时立即清空残留 `cursorGlance`；Popover 设置行新增「复位」按钮且 `resetToDefaultCorner()` 在隐藏态也可落盘默认角落。
- **验证边界**：`scripts/test.sh`（332 项）、`scripts/build.sh`（universal Release `arm64 + x86_64` clean build + `codesign --verify --deep --strict`）、`scripts/test-bridge.sh`（200 项，覆盖 `9×8` 72 帧裁剪、倾斜 `TomyCanvasView` 渲染与逆变换命中、`applyCancelWorkDecision` 及 `TBReminder` 自动关闭）、`scripts/test-launch-context.sh`（8 项）全部通过；真实 AppKit 渲染图与无头 Chrome v11 预览已目视核验。未改动真实用户 `sessions.json` 或工作区先前暂存改动。
- **安装（2026-11-18 16:01，用户明确确认修复并更新正式版）**：安装前检测无活跃 `TomatoBar Personal` 进程；以通用架构（`x86_64 arm64`、`3.10.0` / build `7`）经 `ditto` 原子替换至 `/Applications/TomatoBar Personal.app`，可执行文件 SHA-256 `c8c5d2e2e540918b255127ddcd51743c134fc2bf5df5f0350322526eb4526c9f`、`Assets.car` SHA-256 `8078345efd7331fbc24236a338024fa350142d8b87d482a44b989263181b29e0`，与已验 Release 构建一致；`codesign --verify --deep --strict --verbose=1` 通过并已启动唯一运行实例（pid `98217`，无 `TomatoBar Personal` 崩溃报告）。pre-v11 旧正式版备份保留在 `../TomatoBarBuildBackups/TomatoBar Personal 3.10.0-build7 backup 2026-11-18.app`（可执行文件 SHA-256 `df137ab513e0d56c481da4fca93afc801fa5b814a2917ebeec344fcb4b222e0e`）。安装前后真实容器内 `sessions.json`（受 TCC 保护仅读 `stat`）大小恒为 `38062` 字节、mtime 维持 `Nov 18 15:23:11 2026`，未操作任何真实计时/记录。

历史更新：2026-11-18，by Antigravity · 单宠极致版「番茄仔 Tomy v10」@2x 原生引擎落地：
- **美术与 `@2x` Retina 图集**：新增 `TomatoBar/Assets.xcassets/TomyAtlas.imageset`（`@1x` `384×832` / `@2x` `768×1664`，单格 `96×104` / `192×208`，8 态完整动作：`Idle`、`Work`、`Paused`、`Rest`、`Celebrate`、`Wave`、`Drag`、`Sad`），全落地态脚底基线与柔和接地投影统一（`feet_y1` 跨度 `0px`，`torso_cx` 跨度 `1.50px`），彻底消除穿模、帧间漂移、脸部错位与挥手闪脸。
- **两层高内聚实现**：
  - `TomatoBar/TomyPetModel.swift`（纯值状态机与随机微动作调度器，零 UI 依赖，纳入 `scripts/test.sh`）：解耦固定 GIF 循环节拍（待机 `3.6–6.4s` 随机单/双眨眼与偶发轻招手；专注快敲簇 + 读屏停顿 + 自然眨眼、冲刺期提速；休息端杯冒热气呼吸 + 间歇轻抿）；支持拖拽松手重力下落 + 脚底微压扁回弹（`TomyPose`）、放弃专注触发 `Sad`、完成触发 `Celebrate -> AttentionWait` 间歇招手提醒，以及 `Reduce Motion` 静帧冻结。
  - `TomatoBar/TomyDesktopPet.swift`（轻量 AppKit `NSPanel` 宿主与 CoreGraphics 精灵画布）：一次性预烘焙 `24×26` `O(1)` 像素透明穿透掩码，废除旧版 `12Hz` 全局轮询定时器，改用单次 `nextWakeDelay` 动态唤醒（待机睁眼驻留期 0 唤醒）；单击常规态仅触发 `Wave` 招手防误触（待确认态单击确认）、双击开主窗口；新增「锁定位置并穿透 + 鼠标移入 `28%` 自动半透明避让（Auto-Ghost，按住 `⌥` 临时恢复移动）」、Dock/屏幕边缘磁吸停靠、按需悬停微胶囊与原生右键菜单（含快捷切任务）。
- **验证边界**：`scripts/test.sh`（321 项）、`scripts/build.sh`（universal Release `arm64 + x86_64` + `codesign --verify --deep --strict`）、`scripts/test-bridge.sh`（144 项，含 `@2x` 图集加载、`O(1)` 命中方向、全 8 态真实 `TomyCanvasView` 渲染与 `onWorkCancelled` 断言）、`scripts/test-launch-context.sh`（8 项）全部通过；真实 AppKit 渲染快照已目视核验。尚未覆盖 `/Applications` 正式版（等待用户运行 `scripts/dev-run.sh` 实机体验确认），未修改或读取任何真实用户专注数据；工作区先前存在的暂存旧桌宠清理及 `TomatoBar-Desktop` 改动保持原样未擅自提交。

历史更新：2026-11-15，by Claude Code · 桌宠四人组 A+B+C 改善（基线 `66e94e2` + 上节复查修复）：
- 用户明确要求 A（止血）+B（统一规格）+C（贴图）+“尽你所能改善”。**A**：码小黑工作/完成态不再轮播四张互不相干的构图（显示器换边、朝向翻转、末帧凭空多一只猫），改为工作固定 `pet_chip_work_0`、完成固定两只猫庆祝图 `pet_chip_work_3`；陶土团/码小黑的单帧状态不再空转帧定时器；两只没有逐帧素材的宠物改为 4.2 s 正弦呼吸（`TimelineView` 按时间驱动，隐藏/拖动/减少动态时自动停），完成提醒改为一次 0.18 s 轻跳。
- **B**：新增 `TomatoBar/PetSpriteMetrics.swift`，运行时扫描 alpha 包围盒并裁掉透明留白；旧桌宠统一按“每帧内容适配 104 pt 内容框 + 底边对齐”绘制（`PetSpriteFit.policy = .eachState`），四只脚底线一致、换状态/换宠物不再忽大忽小；桥接断言锁定工作/完成帧与包围盒算法。状态胶囊提取为共用 `PetStatusModel`/`PetStatusPill`，紧凑番茄仔也显示同一胶囊（面板高度 +26 pt），悬停文案共用 `PetMotionState.label`。
- **C**：实测坐姿精灵表主体 alpha 224–254（>97% 近不透明），只有约 1% 亚像素边缘噪点；黑底实际渲染无可见脏边，因此**未改素材**——避免无收益的像素手术。测量与结论记录在 [`BACKLOG.md`](BACKLOG.md)。
- **验证**：隔离渲染 harness 用真实视图 + `Assets.car` 输出 40 张截图（4 只 × 7 状态 + 0.8/1.2 缩放 + 黑底），所有状态的内容底边落在同一像素基线（349 px @2x）；呼吸通过相隔 2.1 s 的两张快照 12,270 像素差异证实。**未做**真实拖动/点击穿透/睡眠/多屏/点击穿透的人工交互验收。
- **复查修复（同日）**：对抗复查发现我引入的 alpha 扫描 Y 轴翻转——扫描自下而上、`CGImage.cropping` 左上原点，非对称素材会裁错条带（码小黑工作图被切掉 20 行桌腿）。已删除翻转；桥接补三条真实素材裁剪断言 + 顶部内容合成图断言（145→151 项）。修复后重渲染 28 个状态：四只旧宠内容底边全部 349 px @2x（修复前 Sprout 暂停态 347），码小黑工作内容高度 191→217 px、完成 182→213 px。同时补上 `generate-showcase-screenshot.sh` 缺失的源文件。复查另报告 13 条候选，其余为低优先级测试覆盖/窗口位移问题，未改运行行为。
- **检查**：295 领域 + 151 桥接 + 49 动画 + 8 合成启动全部通过；`scripts/build.sh` universal Release + 严格签名成功（含最终修改）。首帧冷扫描实测：Sprout 全 7 条带 287.7 ms，但运行时 `.eachState` 只扫当前状态 1 条带（约 41 ms，缓存后为 0），全量扫描仅存在于未启用的 `.perPet` 分支，见 [`BACKLOG.md`](BACKLOG.md)。
- **安装（2026-11-15 23:48，用户明确同意）**：旧运行实例先正常退出，替换为当前源码构建。可执行文件 SHA-256 `ff4d7da1…4bcd4`（3.10.0/build 7，x86_64+arm64），`Assets.car` SHA-256 `9f548c95…dc35` 与构建产物一致，`codesign --verify --deep --strict` 通过并已启动（pid 30266，进程稳定，无崩溃报告）。旧副本备份在 `~/Desktop/TomatoBar Personal 3.10.0-build7 backup 2026-11-15 2348.app`（SHA-256 `274d1b84…e0d9bab`，签名通过）。真实 `sessions.json` 仅在退出旧实例时由应用自身保存一次（`cb5c4263…`→`8ce7a619…`，大小 31,527 字节不变，mtime 23:48:14）；安装与启动未再改动该文件。未开始、结束、编辑或删除任何真实计时/记录。原生窗口内容、真实拖动/点击穿透/睡眠/多屏仍未人工验收。

历史更新：2026-11-15，by Claude Code · macOS 复查修复（基线 `66e94e2`）：
- 用户要求“根据 code review 的结果进行更改”。9 条复查项全部修复：样式覆盖键的 Unicode identity 一致化与重置清理、主窗口行按钮在专注启停时失步（`FocusHistory.Session`，父视图仍只观察 history）、事件名归属（前缀显示名比较、series 改名不覆盖当前选择、init/reload 回填）、分类筛选选中态 `sameTag`、项目历史归属收紧（无 `projectID` 不再追溯当前项目）、桌宠 `onAppear` 不再覆盖真实呈现、汇总缓存只驱逐过滤项、其余标签比较统一。逐条细节见 [`BACKLOG.md`](BACKLOG.md) 顶部。
- **语义变更**：`focusSeconds(forProject:)` 不再让缺少 `projectID` 的旧记录跟随任务当前项目；`Tests/main.swift` 对应断言已更新为“不追溯”。
- **检查**：295 领域 + 127 桥接 + 49 动画 + 8 合成启动全部通过；`scripts/build.sh` Release（universal、严格签名）成功。
- **安装（2026-11-15 17:05）**：用户明确要求更新安装副本。已将当前源码构建的 Release 替换到 `/Applications/TomatoBar Personal.app`（3.10.0/build 7，x86_64+arm64，可执行文件 SHA-256 `274d1b84…e0d9bab`），`codesign --verify --deep --strict` 通过并已启动，进程稳定、无崩溃报告。旧副本备份在 `~/Desktop/TomatoBar Personal 3.10.0-build7 backup 2026-11-15.app`（SHA-256 `299f4bf6…a85a7ba8`，签名校验通过）。安装/启动前后真实 `sessions.json` 字节与修改时间未变（`70cdd746…14f97f`），未开始、结束、编辑或删除任何真实计时/记录。版本号未 bump，二进制内容为 2026-11-15 源码。原生窗口内容、桌宠真实睡眠与多屏呈现仍未实机验收。

历史更新：2026-10-11，by Codex · macOS 修复与简化：
- 用户在复查后明确要求“该修复修复”。基于 `e1cbda5` 实施 P29/P30/P31；详情见 [`macOS修复与简化-2026-10-11.md`](macOS修复与简化-2026-10-11.md)。原审查文档保留修改前证据。
- 项目统计优先使用记录保存的项目，只有旧记录缺少projectID才跟随任务；分类聚合/筛选/去重/自动颜色与图标使用同一Unicode大小写折叠身份；旧桌宠补系统减少动态效果、显示与拖动策略。
- 主窗口父视图观察history，按记录内容缓存最多两个汇总；任务/项目/样式/跨日/时区改变会刷新，普通tick不会刷新统计父视图。清理preparedTodoID/prepareTodo，统一当前任务显示名，并抽取共用任务与标签菜单。
- 291领域 + 49动画 + 111真实桥接 + 8合成启动 = 459项通过；真实Swift/TypeScript互通、universal Release及严格签名通过。使用不同进程名的隔离原生QA，已验证项目/分类/筛选、任务切换、同记录数编辑、样式刷新及草稿标签切换；旧Sprout普通/减少动态真实绘制分别有4/1个不同画面。
- QA已正常退出，合成截图/日志在仓库外备份。旧桌宠减少动态对比注入初始化偏好值，未切换系统全局偏好；系统通知接线已核对，真实睡眠/Space/多屏/登录/VoiceOver仍未全面验收。未替换正式App、读取/更改真实专注数据、发布release或改官网/Windows源码。

历史更新：2026-10-11，by Codex · macOS 代码复查：
- 用户改为要求重新查看 macOS 的 bug 与简化机会。本轮仅更新审查、问题清单及交接文档，生产源码、安装副本和真实数据未修改。
- 基于 `1a93dc0`：P29 项目历史时长重复归属与 P30 Unicode 分类聚合/筛选规则不一致均已用临时合成数据运行复现；P31 旧桌宠遗漏系统减少动态效果已静态确认，原生窗口行为未验收。证据与独立复现见 [`macOS代码复查-2026-10-11.md`](macOS代码复查-2026-10-11.md)。
- 263领域 + 49动画 + 95真实桥接 + 8合成启动 = 415项本轮全部重新运行通过；另观察到真实TBTimer运行约2.2秒发布4次通知、history为0次。没有把通知次数等同于实际页面重算或帧耗时。
- 当前主窗口父视图已观察TBTimer，旧P5“只观察history所以不受每秒更新影响”的前提过时；建议隔离统计刷新，清理无调用的preparedTodoID/prepareTodo，并抽取重复任务/标签菜单。
- P15分类筛选按钮当前已有辅助功能label/value，完整VoiceOver仍待实机验收。手动跳过休息的onAttention属于当前显式确认流程，本轮未认定为确定bug。后续建议先修P29，再处理P30/P31及小步简化。

历史更新：2026-10-11，by Codex · Windows 客户端系统重构：
- 用户授权集中改善 Windows 并重构代码。仅修改 `TomatoBar-Desktop/`、Windows CI 与交接文档；macOS 运行代码、安装包和真实数据未操作。
- 计时/协议/存储、应用事务、平台适配、React 展示与原生桌面生命周期分层；先保存再发布，损坏阻断，失败重试，5秒 checkpoint，重启/睡眠间隔恢复到保存点。
- 已修正取消与结束混用、提前半秒完成、离线时间误计、时长设置丢失、项目归属缺失及子任务入口缺失；设置支持长休息轮次。
- 原生原子文件读写、单实例托盘、原生标题栏、关窗隐藏、退出先保存和无声置顶提醒已接线。宠物仍是窗口内挂件，素材保持 Windows 现有版本；独立桌宠窗口未做。
- 本机 TypeScript 65项与 Rust6项、零警告lint/Clippy、严格TS/生产前端构建通过；真实Swift编解码互通、9组浏览器正常/异常交互、macOS领域263项复验通过。最终源码`6514f33`的Windows与macOS远程CI均通过，EXE/MSI已生成；安装包与验收边界见 [`Windows重构-2026-10-11.md`](Windows重构-2026-10-11.md)。
- 未把本机Rust编译或浏览器检查称作Windows原生实机验收；未发布release或替换本机正式App。

历史更新：最后更新：2026-10-09，by Codex · 完整坐姿双动作已接入并安装到 macOS App：
- 用户明确要求“同步到这个 app”，已将新专注打字、休息捧杯两套完整六帧动作接入原生绘制；素材与浏览器样片逐字节一致，取景、位置校准与时间轴逐项核对。旧站立身体叠加书/枕头/星星的运行路径已撤掉。
- 暂停停在当前动作帧，继续保留动作时间；悬停/缩放不重播，拖动/减少动态效果冻结动画。跨姿态完整角色0.34秒淡入淡出。完成使用对应坐姿静止帧，一次轻微抬身/伸展后停表；没有生成新的专属完成精灵表。
- `scripts/dev-run.sh` 完整通过：263领域 + 49动画 + 95桥接/原生处理器 + 8合成启动 = 415项；universal Release和严格签名通过。独立进程 Tomy Desktop QA 的实际绘制、浮窗内容与专注/休息/休息暂停已视觉检查，并正常退出。
- **已更新、启动 `/Applications/TomatoBar Personal.app`**；唯一实际进程来自安装目录，可执行文件和Assets.car与通过检查的构建相同。旧安装App与安装前后记录快照留在仓库外；当前专注保持暂停，安装前后JSON全部字段一致。没有开始、结束、编辑或删除真实计时/记录。
- 本机版本元数据仍为3.10.0/build7，未更新公开发布包、标签、官网。Windows完全排除。详见 [`desktop-pet-vnext/full-pose-native-qa-2026-10-09.md`](desktop-pet-vnext/full-pose-native-qa-2026-10-09.md)。用户使用反馈与跨窗口点击/菜单/多屏/Space等人工验收边界仍保留，不能称全部桌面行为验收完成。

历史样片记录：2026-10-09，by Codex · 已实际重做专注/休息两段完整姿态样片：
- 用户要求直接动手，已使用内置 ImageGen 重绘两个6帧完整坐姿精灵表：专注电脑在腿上、双手交替敲键盘；休息双手捧杯、举到嘴边喝一口，再放下。身份参考仍是已选第1款番茄，第一版仅提供动作关系。
- 独立预览 `http://127.0.0.1:8764/` 已切换到新 `full-pose-player.js`，双动作对照、80点/放大同步、逐帧、播放暂停、深浅背景、小尺寸与减少动态均实际检查。原否决页面保留为 `scene-v1-rejected.html`，不作为推荐方案。
- 校准每帧叶冠定位并使用统一取景比例，抵消生成网格平移；动作时间轴专注约5.95秒、休息约4.18秒。六次实际渲染截图导出GIF，两套源PNG保留透明背景。见 [`desktop-pet-vnext/full-pose-qa-2026-10-09.md`](desktop-pet-vnext/full-pose-qa-2026-10-09.md) 与生成记录。
- **交付的是两段完整动作样片，尚未获用户视觉验收。** 新姿态未接入macOS代码，当前开发实例仍是先前被否决的七场景代码；正式安装副本未替换。下一步围绕新样片反馈修订，再扩展暂停/完成与原生状态切换。不能称完整升级已经验收。
- 本轮领域263项通过，原生源代码未改，不把上轮403项检查当作新素材原生验收。真实计时和记录未操作，Windows继续排除。

历史审查记录：2026-10-09，by Codex · 用户否决当前场景表现，已重新检查第一版素材：
- 用户认可的是已选第 1 款新番茄形象与首轮待机样片；**不认可 `fef3840` 的七场景动作表现**。代码与开发实例暂保留用于对照，不得称为设计验收通过或继续正式发布。
- 已看原始截图，并检查初始 `PetSprites`、独立单帧图、后来 V7 GIF/条带的全部动画帧。原始专注姿态在电脑前操作，初始休息原稿坐下捧杯；后来的 V7 条带将多种状态统一在电脑场景，不能把它误认为全部初始姿态。
- 当前实现失败点：固定站立身体后添加书、枕头、奖章，手与道具缺少真实动作关系；整张身体旋转无法表达坐下、靠枕或卧下。像素一致、紧凑和测试通过不能替代动作表现。
- 后续设计以原稿的完整动作关系为参考，保留选定新番茄身份，优先制作专注和休息的完整姿态与动作样片，再扩展暂停、完成。角色一致性应约束叶冠、比例、配色和光照，不能禁止手脚与身体姿态变化。
- **Windows 继续排除。** 本次只检查与记录设计反馈，未改运行代码、未重新生成角色或道具、未操作真实计时或记录。

历史实现记录：2026-10-09，by Codex · macOS Tomy 七场景改版（下列检查通过不代表用户认可）：
- 用户认可第 1 款番茄与待机样片，并授权接入 macOS；**Windows 本轮不做**，留待后续集中修整。
- 用户否决了仅靠眨眼和微幅姿态区分状态的方案，认为过于一致。现改为抱书阅读/翻页、合书暂停、侧身靠枕休息、睁眼休息暂停、星星庆祝、醒来伸展；固定已选主体不重画，独立道具层组合。0.34 秒过渡，完成后保留达成场景；悬停/缩放不重播庆祝。
- Tomy 默认可见高度 80 点、窗口 96×96 点，右键三档 64/80/96 点；真实状态/倒计时移至独立悬停气泡，透明鼠标区域随绘制姿态变化。
- 单击延迟至双击判定结束，双击和拖动不会顺带触发单击；隐藏选择不再被启动强制改回显示。隐藏、关闭动画、减少动态效果与完成状态停止动画 Timer。
- 绘制/点击 mask 回归覆盖全部状态与两两过渡。道具旋转边缘存在解析采样差异，点击范围现缓存实际合成 alpha；角色、道具、过渡与遮挡共用可见形状。此前的上下翻转与开发脚本吞检查失败问题保持修复。
- **最终检查：263 项领域 + 43 项动画 + 89 项桥接/原生处理器 + 8 项合成启动，全通过；universal Release 严格签名通过。** 已从 `/tmp` 运行开发版，`/Applications` 仍是 3.10.0/build 7 的原安装副本，未发布新版本。
- 七场景原生渲染与真实浮窗内容视觉已检查，浏览器页支持七状态切换与对照，见 [`desktop-pet-vnext/scene-qa-2026-10-09.md`](desktop-pet-vnext/scene-qa-2026-10-09.md)；跨窗口点击、菜单/拖动、真实 Space/多屏/睡眠/VoiceOver 仍有人工验收项，见 [`desktop-pet-vnext/native-qa-2026-10-09.md`](desktop-pet-vnext/native-qa-2026-10-09.md)。不将合成检查描述为桌面行为完全通过。
- 真实数据备份在仓库外通过访达完成。既有记录可见，观察期间新增短记录暂保留并询问来源；没有声称整个会话的数据逐条不变，没有提交真实记录或截图。

历史更新：2026-10-09 · 已选择首轮第 1 款形象并完成独立浏览器待机样片，原记录见 [`desktop-pet-vnext/design-qa.md`](desktop-pet-vnext/design-qa.md)。浏览器页现升级为独立七场景样片；原待机验收不作为新场景验收证据。

历史更新：2026-10-07，by Antigravity · Windows 平台拓展（TomatoBar-Desktop）落地与核心闭环完成：
- 跨平台工程建立：在仓库内新建 `TomatoBar-Desktop` 跨平台子工程，基于 Tauri 2.0 + React 18 / TypeScript + Vite 构建；
- 数据层 100% 对齐：TypeScript 领域类型与计时状态机严格对齐 macOS `State.swift`（基于 segment、以 deadline 封顶、checkpoint 防断电恢复、UUID 唯一标示），编写 Vitest 自动化单元测试通过；
- 完整功能复刻：大倒计时、阶段流转（专注/休息/暂停/提前结束）、待办清单联动（支持 `#tag` 解析与大任务关联）、日色块流时间轴、周分类堆叠柱、月度热力日历、历史记录查看与编辑、完全无声置顶提醒；
- 像素桌面宠物：完整迁移 Tomy 与 植小芽 Sprout V3 像素精灵表（100px 尺寸），基于 Canvas/CSS 实现确定性动画状态机与拖拽悬浮窗挂件；
- 存储与扩展预留：抽象 `IStorageProvider` 接口，V1.0 支持本地持久化与双端 `sessions.json` 导出/导入互通，为后续云同步预留标准接口；
- CI 自动化工作流：编写 `.github/workflows/windows-build.yml`，配置 GitHub Actions `windows-latest` 自动化流水线，推送时自动打包 Windows `.msi` 与 `.exe` 安装包。
- 质量保证：领域测试 263 项（Swift） + 7 项（TypeScript）全部 100% PASS，Vite 编译无报错。

历史更新：2026-10-06，by Antigravity · Desktop Pet 植小芽 Sprout V3 确定性动画集成与 Runtime QA：
- 集成 Sprout V3 确定性精灵表：彻底解决 110px 尺度下各状态混淆问题，明确三大独立剪影 Master —— IDLE（盆栽小芽轻微眨眼摇晃，8帧）、WORK（出盆抱书翻阅学习，10帧）、REST（侧靠空盆横卧熟睡冒泡，8帧）；
- Phase-aware Pause 架构：重构暂停状态映射，Work Paused（4帧抱书发呆+暂停符）与 Rest Paused（4帧卧睡发呆+暂停符）区分不同剪影与业务上下文；
- 状态机与生命周期：WorkFinished（8帧成长开花）与 RestFinished（8帧苏醒伸展）采用 `.onceHold` 播放一次停留在末帧并注销 Timer；禁用全局弹跳变形（`microYOffset = 0`, `microScale = 1.0`）；
- 质量闸门：263 项领域测试 + 70 项真实桥接测试（含 Sprout V3 7状态专属断言）+ 8 项合成启动检查 100% 全绿；Release 严格签名与 macOS 真实运行视觉验证通过；Tomy V7 零回归；V2 资源完整保留作为回退。

---

## ⚠️ 做 UI 自动化前必读：同名进程陷阱

本机可能同时存在**多个进程名都是 `TomatoBar Personal`** 的实例（正式版 + QA 变体）。
此时 **System Events 的进程定位完全不可靠**，本轮实测：

```
first process whose bundle identifier is "…QA13"    →  返回 pid 17294（正式版！）
first process whose unix id is 40847（QA13 的 pid）  →  读到的 bid 是 com.dilyar.TomatoBarPersonal（正式版的！）
```

即：**按 bundle id 过滤会串到按名字匹配的第一个进程；连按 pid 定位后读属性也会串。**
本轮曾因此在不知情的情况下读到正式版界面（`2 段 / 9分钟 / 旧提示文案`），
**若再往下点一次「删除记录」，删掉的就是用户真实数据。**

**规则**：

1. UI 自动化前**必须先确认只有一个同名进程**，或先退出正式版
2. 每次交互前**读回界面文本做身份核验** —— QA 数据与正式版数据必须能一眼区分
   （本轮：QA13 = 6 段/1小时55分/新提示文案；正式版 = 2 段/9分钟/旧提示文案）。
   看到意料之外的数值立刻停手
3. 操作真实用户数据前先做快照（本轮：`TomatoBarBuildBackups/sessions-prod-before-UIQA-*.json`）
4. 更彻底的做法是让 QA 变体**进程名也不同**。本轮试过 `PRODUCT_NAME="TomatoBar QA13"`，
   与 LaunchAtLogin 的登录辅助 bundle 冲突（`Multiple commands produce …TomatoBar QA13.bundle`），**未解决**

另：本机**没有屏幕录制权限**，`screencapture` 报 `could not create image from display`，
所以视觉验收做不了，只能靠辅助功能树 + 落盘数据比对。

**2026-09-30 新链路补充**：本轮使用 `@oai/sky` Computer Use，已实际截取并检查主窗口、
popover 和到时提醒窗。上面的限制来自旧 System Events / screencapture 链路，不能据此否定本轮截图。
原生确认框截图仍为空白，原生菜单层未被截入，二者只确认 AX 文本与安全返回；完整 VoiceOver、
键盘遍历、真实登录/Dock/Space 未验收。详情见 [`UI精细化检查-2026-09-30.md`](UI精细化检查-2026-09-30.md)。

---

## 当前状态

| 项 | 值 |
|---|---|
| 正式安装副本 | `/Applications/TomatoBar Personal.app` 当前为 **1.6.0（V1.6.0，build 9）**（`x86_64 arm64`，旧版 `3.11.0 (8)` 备份于 `~/Backups/TomatoBarPersonal-Phase0.5D-pre-1.6.0-20261207/`） |
| HEAD | Phase 0.5D `V1.6.0 (9)` 已完成发版（`v1.6.0` tag + Release）、`gh-pages` 官网部署与本地安全覆盖安装（以 `git log` 为准） |
| 工作区 / 工程路径 | 正式本地仓已迁至 `~/Developer/TomatoBar`（脱离 Google Drive 实时同步，0 处 FileProvider 属性）；原目录 `~/Developer/番茄钟项目/TomatoBar` 仅作历史备份只读保留 |
| 远程与分支 | `origin` = `mikilolipop/TomatoBar-Personal`（**public**；个人主线 `main` 已快进对齐 `feature/personal-focus`）；`upstream` = `ivoronin/TomatoBar`（只读基线） |
| 发布入口 | [V1.6.0 / v1.6.0](https://github.com/mikilolipop/TomatoBar-Personal/releases/tag/v1.6.0) 为当前 `latest` Release（仅含 macOS 双架构 DMG/ZIP）；[官网下载页](https://mikilolipop.github.io/TomatoBar-Personal/)（已同步部署 `V1.6.0`） |
| 用户真实数据 | 本轮仅离线只读备份至 `~/Backups/TomatoBarPersonal-Phase0.5A-20261206/user-data/` 并完成结构与校验和核验（40,026 字节，58 records / 15 todos / 5 projects），未修改正式容器数据 |
| 测试与 CI | `.github/workflows/main.yml` 已恢复触发 `main`、分支、`v*` 与 PR 纯验证；本地验证以 `scripts/test.sh`、`scripts/build.sh`、`scripts/test-bridge.sh`、`scripts/test-launch-context.sh` 实测为准 |
| git 身份 | 本仓库 `--local`：`mikilolipop <207336577+mikilolipop@users.noreply.github.com>` |

### 原版 TomatoBar 已退役

`/Applications/TomatoBar.app`（v3.6.1，`com.github.ivoronin.TomatoBar`）本次会话中**移入废纸篓**
（重命名为 `TomatoBar (原版 v3.6.1).app`，可恢复）。菜单栏现在只有一个图标。

其容器数据 **`~/Library/Containers/com.github.ivoronin.TomatoBar` 按用户要求原样保留**，
作为下一版的测试数据源。归档副本（逐字节校验一致）：
`~/Library/Application Support/TomatoBarBuildBackups/original-container-20260928/`

> 注意：该容器受 macOS TCC 保护，普通终端读不到（`cat`/`cp` 均 Operation not permitted，
> 只有 `stat` 可用）。本会话已通过给 VS Code 授予「完全磁盘访问权限」解决。
> 若后续 AI 读不到，先检查宿主进程的 FDA 授权，并**优先使用上面的归档副本**（不受 TCC 限制）。

### 备份链（四重）

```
git 提交 8fb1e74 + 私有远程 origin
~/Library/Application Support/TomatoBarBuildBackups/
  ├── TomatoBar Personal-v1.0.app          旧版应用（二进制）
  ├── TomatoBar Personal-v1.1.app          旧版应用（二进制，本次会话新增）
  ├── original-container-20260928/         原版容器完整副本
  ├── sessions-v1.1-20260928-144502.json   V1.1 时期数据快照
  └── TomatoBar-source-snapshot-20260928-180504.tar.gz   19MB 源码快照（含被 gitignore 的 QA 截图）
```

tarball 是首次提交前的应急措施。有了 git + 远程后必要性下降，但**它是唯一含 16MB QA 截图的副本**，删除前需确认。

---

## 进行中

**当前macOS事项（2026-10-11）**：P29/P30/P31及统计/菜单简化已实施，459项及签名构建通过，隔离原生检查范围见修复文档。正式安装副本未更新；后续安装或发布需根据用户请求安排，系统偏好切换/睡眠/多屏等原生边界仍待验收。

**Windows后续事项（2026-10-11）**：系统重构和浏览器验收已完成；Windows CI安装包结果记录在本轮重构文档。后续按文档执行真实Windows安装、旧数据迁移、托盘/后台/睡眠/DPI验收。独立跨应用桌宠和最新macOS姿态迁移不属于已交付功能。

**历史桌宠事项（2026-10-09）**：新完整坐姿打字/捧杯已接入并安装到本机App，暂停/继续与完成收尾接线已完成。待实际使用反馈，再决定专属完成动作或进一步桌面交互验收及公开发布；Windows明确排除。以下旧版遗留事项保留为历史交接参考，不表示本轮重新启动这些工作。


**V1.3.2 已正式发布**（内部版本 3.9.2，build 3，见 [`V1.3.2更新说明.md`](V1.3.2更新说明.md)）；本机仍运行带相同主分类修复的 3.9.1 / build 2 安装副本。
用户明确要求：这一版先把已经做完的功能定稿装上用，剩余问题不在本轮范围内解决。

分类视觉方案在 [`分类视觉设计.md`](分类视觉设计.md)，**设计已定稿，代码尚未按新格式实现**
（当前仍是纯 SF Symbol 字符串，兼容规则见设计文档）。
P1/P2/P8 的候选补丁**已在生效路径上**（`App.swift` 的 `launchContext.observe` 采样、
`shouldShowInitialWindows` 门控、`windowWillClose` 降级 accessory 均为现网代码，2026-09-29 本轮
对照源码确认；此前"尚未合入生效路径"的记载已过时），仍需真人按 [`V1.3验收清单.md`](V1.3验收清单.md)
在真实登录场景验收后才能宣布行为合格。

| 条目 | 当前状态 |
|---|---|
| 解码兼容性 | 同意现有实现；独立合成旧结构 oracle + 可选日期/必需字段/嵌套 tags 等 42 项新增断言通过 |
| 删除 | 真实 TBTimer 成功、重复调用、写失败、history 发布已测；alert 键盘默认/外部关闭/连点的实际 UI 序列未测 |
| **P12** | ✅ **已修复**（`996cdf8`）：落盘按规范标签重写键 + 解析别名回退 |
| **P13** | ✅ **已修复**（`996cdf8`）：样式改为 delta 合并提交，不再整图覆盖 |
| **P14** | ✅ **已修复**（`996cdf8`）：判定谓词移入 `FocusState.categoryFilterStillMatches`，两种语义进领域测试 |
| **P15** | 2026-10-11源码勘正：MainWindow.swift已接线accessibilityLabel/value；本轮未重新进行VoiceOver实机验收，旧“尚未加label”的描述过时 |
| P1 + P2 + P8 | **补丁已在生效路径上**（App.swift 实际接线，本轮核实），但**真人登录、Dock、焦点验收未做**：按 V1.3 验收清单执行后才可宣布行为合格 |
| P10 / P11 | popover 删除入口、VoiceOver 体验、Return/Esc 键盘实测、恢复自动图标 —— **仍未真人验证**，V1.3 不声称这些通过 |
| P3 / P4 / P6 | 沿用此前决定，未动；P3（长休息图标）作为已知问题写入 V1.3 更新说明 |
| P5 | 2026-10-11已隔离父视图到history，缓存最多两个汇总，补跨日/时区通知与内容失效回归。真实tick不发布history通知，原生编辑/样式/任务刷新已验；未进行大数据量页面耗时测量 |
| P29 / P30 / P31 | 已修复，领域/桥接与隔离原生绘制通过；旧桌宠全局偏好切换及睡眠等生命周期仍待原生验收，详见本轮修复文档 |

## 下一步（V1.3 定版之后）

本轮授权修复的P29/P30/P31及小步简化已完成。后续按用户需要安排正式App更新或发布，并补系统偏好切换/睡眠/多屏/登录等原生验收；Windows安装包及原生生命周期仍按Windows重构文档等待实机验收。下方保留之前的旧版事项，P5“暂不修”已由本轮明确授权和实施结果取代。


V1.3 已按用户决定定稿上线，不再往这个版本里加东西。后续事项按优先级：

1. **真人跑一遍 V1.3 验收清单**（`docs/V1.3验收清单.md`）：开「登录时启动」→ 登出登入
   验证登录静默；关窗看 Dock 图标。**补丁已在生效路径上**（见上方勘正），验收不过就要改代码,
   而不是"还没启用"。顺手加验本轮三个人工项：00:00 附近连点「取消专注」（P25）、
   两窗并开并发编辑同一记录看拒绝提示（P26）、断盘时点「结束本组」面板不关（P27/P16）。
2. **P15**：给概览分类筛选按钮补 `.accessibilityLabel`，一并处理 P11（同属无障碍债，
   都是加一行 label 的事，可以合并一个提交修完）。
3. 分类视觉像素素材：由 Codex 按设计文档交付，届时才需要真正改代码接像素资源。
4. P3（长休息图标）、P4/P5/P6：维持"暂不修"，没有新证据不重新评估。
5. V1.3 若之后有小的稳定性修复，可以直接在 3.9.x 补丁版本里出，不必等下一个大版本。

### 视觉验证遗留项（V1.3 未覆盖）

- 往 `scripts/seed-qa.py` 加几段**亚分钟记录**，用于视觉验证 `FocusCharts.tileWidth` 的
  `max(44, …)` 最小宽度分支。该分支在 UI 层，`scripts/test.sh` 编译不进去，**只能靠眼睛看**。
  注意：QA12 沙盒容器还在，但 **QA12 的 .app 本体已不存在**，需先造一个 QA12 bundle ID 的构建变体；
  QA13 已经在本轮建过并可用（见「QA13 复现方式」），不必复用 QA12。

---

## 最新决策（2026-09-30，Widget 全面取消）

用户明确决定**不再保留桌面 Widget**。当前清理范围：删除 `TomatoBarWidget` appex target 与目录、`WidgetSnapshot.swift`、App Group entitlement、Timer 的 WidgetKit/snapshot 发布、App 的 Widget `open/todo` deep-link 分支，以及测试/CI 对 Widget 文件或 appex 的依赖。

**保留项**：Personal Team（Team `Z9PY2WFY9C`）Automatic signing + `-allowProvisioningUpdates` 的本地签名契约继续有效；CI 仍是「不签名构建 + ad-hoc 重签主 app」的编译门。主 App 继续保留 App Sandbox，`sessions.json` 数据位置与现有用户数据均不迁移。

下面的 Widget 第一轮/签名排障记录仅作为**历史 postmortem**，不再代表当前产品方向。后续 agent 不应重新加入 Widget target、App Group 或 WidgetSnapshot，除非用户再次明确提出。

---

## 历史记录（已取消）：2026-09-30 Widget 第一轮：编译被炸根因定位+修复，签名契约悬而未决

**云端经 Drive 交了 Widget 初版**：`TomatoBarWidget/`（appex target + Info.plist + entitlements）、
`WidgetSnapshot.swift`（纯 Foundation 领域文件，已并入 test.sh 编译,214 项全绿）、
Timer/App 以 `#if canImport(WidgetKit)` 发布快照到 App Group `group.com.dilyar.TomatoBarPersonal`。

**BUILD FAILED 根因（已修，本地 pbxproj）**：主 target 两份配置被加了
`SYSTEM_FRAMEWORK_SEARCH_PATHS += $(SYSTEM_LIBRARY_DIR)/PrivateFrameworks`。本机运行系统
（macOS 27 beta）的 PrivateFrameworks 里有一个**无 Headers 的 ExtensionFoundation.framework 壳**,
搜索优先级压过 SDK 副本 → 模块扫描/PCM 必然 "file not found"（Network 同炸）。WidgetKit 一进来
就触发,与签名无关。删除两处该行后 `CODE_SIGNING_ALLOWED=NO` 全量编译通过。**云端注意：
pbxproj 不要再加回 PrivateFrameworks 搜索路径；Widget 代码不需要任何私有框架。**

**未决：签名契约**。App Groups 是受限 entitlement,xcodebuild 规划期对
「Manual + ad-hoc + 无 profile」直接报 requires a provisioning profile（主/子 target 一起挂,
build.sh 现行契约过不了）。实验矩阵：
- `CODE_SIGNING_ALLOWED=NO` 构建 + 手工 ad-hoc 重签 helper→appex→app：codesign --deep --strict 通过
- 但重签产物**运行时 widget 未注册**（pluginkit 无记录、Group Containers 无 snapshot 文件,
  快照发布路径可能也依赖扩展注册）→ ad-hoc 大概率喂不饱 WidgetKit,macOS 期望真实开发证书 + Team
- 本机钥匙串有一枚 `Apple Development: …(W37XN6F9LP)` 证书,但 Xcode 未登录对应 Apple ID
  （`-allowProvisioningUpdates` 报 No Account for Team）→ **需要用户在 Xcode Settings > Accounts
  登录该 Apple ID**,然后试 `CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM=W37XN6F9LP
  -allowProvisioningUpdates`（wtest8 曾 BUILD SUCCEEDED 但那是 identity 空 = 未签名的假绿,勿以此为准）

**一旦定了签名路线,三处要联动**（云端决策 + 本地验证）：build.sh、test-bridge.sh、
.github/workflows/main.yml（CI 无账号,只能继续 CODE_SIGNING_ALLOWED=NO 编到构建产物为止,
`codesign --verify` 那步要按新契约改写或删除）。

**⚠️ 事故现场（待用户收尾）**：实验期间新旧两个同 bundle id 实例并存
（51418 = TomatoBar-personal-build 旧版,58821 = TB-wtestA 实验版,写同一容器）。
用户当时正在 workFinished 流程,未强杀。**请用户在弹层完成/取消本段后,把两个实例都退出**
（弹出层「退出」按钮）,然后重跑 `sh scripts/dev-run.sh` 恢复单实例基线。

### 后续（同日,签名契约已定案,新 blocker 出现)

**定案过程**：用户登录 Xcode Apple ID → GUI 给两个 target 切 Personal Team +
Enable Development Signing（Team 实际标识 `Z9PY2WFY9C`,证书名里的 `W37XN6F9LP` 是另一层 id,别混）。
CLI 复验：普通 `xcodebuild` 即成功,`codesign --deep --strict` 过,**appex 在 pluginkit 注册成功**
（`com.dilyar.TomatoBarPersonal.Widget(3.9.0)`）——真证书路线对,此前 ad-hoc 产物根本不注册。

**新 blocker（待决策,非 bug）**：免费 Personal Team 生成的 Xcode Managed Profile
**不含 `com.apple.security.application-groups`**（解码 `embedded.provisionprofile` 实证）→
运行时容器不挂载、`containerURL` 返回 nil、快照静默不落盘（catch+NSLog）,Widget 永远 placeholder。
App Groups 是付费开发者计划能力。三条路：
1. **入付费开发者计划**（$69/年）——现有代码零改动,profile 重新生成即通,最干净；
2. **换无沙盒数据通道**——主 app+appex 去掉 App Sandbox（直接分发不强制沙盒）,
   快照走普通共享路径（如 `~/Library/Application Support/TomatoBarPersonal/`）,
   代价：放弃沙盒卫生 + 数据容器迁移路径要想清楚（现 sessions.json 在沙盒容器里）;
3. **搁置 Widget**——保留注册好的壳,数据通道等 1/2 定案。
决策属产品级 → 用户 + 云端。**在此之前 Widget 视为「已编译、已注册、无数据」状态。**

**契约落码（本 commit）**：`build.sh` 弃用 ad-hoc 三连参数,改项目自带 Automatic 签名 +
`-allowProvisioningUpdates`（免费 profile 7 天滚动,CLI 可自动续）；CI 无账号,改为
「CODE_SIGNING_ALLOWED=NO 构建 + ad-hoc 重签 appex/app + 严格校验」（本机验证过整条管线）,
CI 产物明确标注**只是编译门,不可运行**。pbxproj 中云端引入的 `SYSTEM_FRAMEWORK_SEARCH_PATHS`
已删且未被 Xcode GUI 重新引入。**云端注意**:pbxproj 现含 Team `Z9PY2WFY9C` 与
macosx 专属 identity 行,属本机契约的一部分,不要 Drive 反向覆盖;改动前先 `git pull`。

---

## 刚做完（2026-10-04，跳过休息 + 任务标签关联与预设 + Popover 记录折叠 + Bluebird 风格专注工作流）

针对用户指出的四个核心使用痛点（无法跳过休息、任务无法提前选标签、Popover 记录占用视线、多轮专注任务概念分散）完成全套领域、桥接与 UI 改造：

1. **跳过休息（Skip Rest）**：
   - `State.swift` 新增 `skipRest(at now: Date)`：支持从 `.rest` 或 `.workFinished` 瞬时进入 `.restFinished`（「准备下一轮」状态），保留已完成轮数 `rounds`，保留绑定任务与长休息周期，不记休息时间为专注时间。
   - `Timer.swift` 新增 `skipRest()` 桥接并持久化落盘。
   - UI 全面接入：
     - 到时浮动提醒窗（`Notifications.swift`）在专注完成提示时提供 `[跳过休息]`，点击后直接停在准备下一轮状态，无需被迫进入休息或结束整组；
     - 菜单栏 Popover（`View.swift`）在休息态区分 `[跳过休息]`（进入下一轮准备）与 `[结束本组]`（归零重置）；
     - 主窗口 `TimerCard` 与 `ExpandedTimer`（`MainWindow.swift`）休息态同步提供跳过与结束本组。
2. **任务标签关联与输入前/自由专注选标签**：
   - `FocusTodo` 新增 `tags: [String]`（使用 `decodeIfPresent` 严格向后兼容历史旧 sessions.json，无迁移负担）。
   - `FocusTodo.parseInput(_ raw: String)` 支持快速解析行内 `#标签` 语法（例如 `完成力学大作业 #学习 #期中复习`）。
   - `FocusState` 新增 `draftTags`、`activeTags` 及 `knownTags`（聚合历史记录、待办和草稿标签）。
   - Popover 和主窗口自由专注模式增加标签选择 Pill（支持已有标签与建议分类一键选择），专注开始时将草稿标签固化为记录首分类；待办行提供标签显示与快速设置菜单。
3. **菜单栏 Popover 记录面板折叠**：
   - `TBPopoverView` 增加 `@AppStorage("popoverTabsCollapsed") private var isTabsCollapsed = true`。
   - 默认折叠下方记录/时长/设置面板，仅保留计时与专注输入区域，消除纵向视线干扰；
   - 点击 Tab 标签或右侧 Chevron 可平滑展开/折叠，记忆偏好；编辑单条记录时自动展开以确保可用性。
4. **Bluebird 风格专注任务流（绑定目标任务持续专注）**：
   - `FocusState` 引入 `currentTodoID: UUID?`，任务选择具有粘性（Sticky），跨番茄钟轮次持久保持，无需每轮重新指定；
   - 单任务累计专注时长清晰可见；
   - Popover 与主窗口提供醒目的 `🎯 当前任务` 提示条（显示当前任务、对应标签及累计已专注时间），支持随时在待办间切换，或点 `✕` 切回自由专注；
   - 完成任务或删除任务时自动解绑，不影响正在运行的专注记录归属。
5. **测试与开发验证闭环**：
   - 领域测试由 214 项扩充至 **242 项**（涵盖跳过休息、启动标签规范化、粘性任务生命周期、旧数据反序列化兼容性及 `#tag` 解析）；
   - 真实 `TBTimer` 桥接测试由 40 项扩充至 **46 项**（验证真实磁盘存储事务、跳过休息落盘、当前任务上下文与草稿标签记录）；
   - Universal Release 干净编译通过，codesign 严格校验通过；`scripts/dev-run.sh` 5 步全绿，新构建已在 `/tmp` 启动运行。

## 刚做完（2026-10-01，官网重设计，已发布）

- 用户选择第二视觉方案，明确否决第一/第三方案；按照片批注修正主截图比例，并按后续指令完全移除下方截图。底部与页头复用原生 PixelTomato，未使用平滑 3D 番茄。
- `site/index.html`、`styles.css`、`script.js` 采用左文案/右完整截图、三列专注流程、纯文字隐私介绍、下载横幅、可展开安装指南；保留真实 DMG/ZIP 下载、MIT 与上游署名及 nafi / Chiwawa / ElF 鸣谢。
- 唯一主截图使用已公开的合成示例图片，2360 × 1584 原比例；点击可放大，Escape/关闭安全返回；安装指南锚点会展开，复制命令只复制文字，不执行。
- 1440、768、390、320 四个 CSS 宽度均实看并量测，无横向溢出。修复手机像素图被 grid 压缩、移动导航优先级回归及小点击区域。`site/design-qa.md` 最终 passed，旧根目录 `design-qa.md` 历史记录未改。
- 本地浏览器主交互、空控制台错误/警告、JavaScript 语法、资产存在、静态下载与实时 latest Release 对照通过；领域 214 项通过。原生 app 源码和用户使用数据未变。
- 网站源码提交 `bd0e041` 已推送；Pages 提交 `29e27a0` 状态 built，公开 HTTPS 的 HTML、CSS、JS、像素图与图标 SHA-256 和本地均一致。线上桌面 1280px 与手机 390px 实读、截图及大图/安装指南交互正常，控制台无错误/警告；源码 CI run `36818083205` 在最后一次检查时仍 in_progress，未将它声称为通过。
- 截图、生成视觉稿、同输入对比、在线文件校验和发布收据在仓库外 `Website-Redesign-20261001/`；用户批注图与实际使用数据未提交。旧的根目录历史验收文件未改。

## 刚做完（2026-10-01，V1.3.2 GitHub 同步）

- 版本升为 3.9.2 / build 3；新增 V1.3.2 更新说明，README 与下载页指向新版。此前发布内容及标签保留。
- 214 项领域、40 项桥接、8 项合成启动事件检查通过；universal Release 与严格签名通过。
- DMG / ZIP 从本次构建的副本制作并重签为 ad-hoc，移除开发 profile；只读挂载、解压、版本、架构、签名、可执行文件一致性及 SHA-256 均已验证。
- GitHub release 已正式发布并成为 latest，两个资产的远端 digest 与本地一致；通过公开下载链接重新下载，两包 SHA-256 均匹配。
- `v3.9.2` / `8d4836e` 的分支与标签 CI 均 success；官网下载页部署至 gh-pages 提交 `acb658e`，Pages 状态 built，HTTPS 实读新版 DMG/ZIP、修复说明及更新说明链接全部正确。
- 本轮未替换或重启正在使用的本机安装副本；它已包含同一主分类修复，版本标记仍为 3.9.1 / build 2。

## 刚做完（2026-10-01，Codex 主分类菜单点击修复）

- 用户报告：记录编辑器主分类右侧箭头点击无响应。此前 `41cb08e` 使用空 `Color.clear` 菜单标签，在更宽的 overlay 绘制分类名称与箭头；原生菜单的鼠标目标没有随 overlay 扩大，辅助功能点击能展开不能证明可见箭头可点。
- `View.swift` 新增局部 `CategoryMenuButton`：使用明确尺寸的 `NSPopUpButton`，原生控件负责完整 170×34 点击区域与菜单选择；原有配色、名称与箭头通过不接收事件的 overlay 绘制，关闭原生额外箭头。保留已有/建议分类分组、当前分类标记、辅助功能名称与草稿提交逻辑。
- 实机验证：主窗口记录编辑器中，以截图坐标点击右侧箭头和名称区域均展开菜单，选择建议分类后主分类及图标更新；取消草稿返回。最终安装副本再次通过右侧箭头鼠标点击检查。未点击保存或删除真实记录。菜单栏编辑器复用相同控件，但其独立入口未在本轮实测。
- 验证：`scripts/dev-run.sh` 的 214 项领域、40 项真实桥接、8 项合成启动事件检查与 universal Release/严格签名校验通过。原生菜单内容以 AX 树核验，菜单层截图仍不作为完整视觉验收证据。
- 安装边界：仅更新本机 `/Applications/TomatoBar Personal.app`，保留旧应用及数据快照；版本元数据仍为 3.9.1 / build 2。公开 release/tag/下载页与发布包未更新，不能把此次修复当作已分发给其他用户。
- 安装前后快照逐条比对：6 条记录、1 个待办、分类样式均一致，只有 checkpoint 改变。Sky 在替换同路径应用并重启后曾缓存旧进程，使坐标点击报 `noWindowsAvailable`；重置 `node_repl` 并重新获取当前应用状态后恢复，不能据此误判应用菜单失效。
- 已否决：直接把自定义 HStack 放回 SwiftUI `Menu` 标签，原生 borderless 渲染仍压缩宽度并把图像移到左侧，未达到原有布局与完整点击区域的要求。

## 刚做完（2026-10-01，Codex 第一批客户鸣谢）

- 用户明确要求公开鸣谢第一批客户，按提供的称呼与大小写写入 **nafi、Chiwawa、ElF**。
- `README.md` 新增「鸣谢」；`site/index.html` 在安装说明下方新增同名卡片，页脚提供锚点入口。
- 文案只感谢信任与支持，不附加身份、联系方式或未经提供的反馈；这是用户授权的署名鸣谢，外部反馈文档仍执行匿名约定。
- 验证与发布：214 项领域基线通过，`git diff --check` 通过；提交至 origin 后通过 `scripts/deploy-site.sh` 同步 GitHub Pages，再检查公开 HTTPS 页面。本地 `file://` 预览刷新受浏览器策略阻止，不绕过该限制。不更新应用版本或发布包。

---

## 刚做完（2026-10-01，Codex 正式安装与发布准备 V1.3.1）

- 用户明确授权正式安装及 GitHub 同步。版本升级到 3.9.1 / build 2，设置页从 Bundle 元数据读取真实版本。
- `scripts/build.sh` 默认构建 arm64 + x86_64，Automatic Personal Team 签名契约保留。
- `scripts/dev-run.sh` 完整闭环通过：214 领域 + 40 真实桥接 + 8 合成启动，Release 与严格签名通过。
- 旧安装应用已备份，阶段目录校验后替换到 `/Applications`；当前唯一进程来自安装目录，设置与历史已实读。
- 安装前后 4 条记录、1 个待办和分类样式一致，仅 checkpoint 正常更新；私有快照放在仓库外。
- 发布副本从同一 universal 产物制作，host/helper 重新 ad-hoc 签名；DMG 校验、只读挂载和 ZIP 解压签名核对通过。
- README/版本表/安装签名说明、最新更新说明、下载页静态兜底链接及两处宣传图同步。
  宣传图采用本轮合成数据 UI 截图，不包含真实使用数据。
- 真实登录、Intel 实机及完整无障碍验收仍未完成，详见更新说明。

## 刚做完（2026-09-30，Codex Computer Use UI 精修）

- 根据修改前截图修复上部统计卡片过矮、日色块第二行裁切、月历越界、概览记录名称拥挤。
  实际检查 960×620 / 1180×760 / 1460×920，以及 2026 年 8 月的六行月历。
- 小动作图标统一命中区域；待办播放图标放大，复选/更多/编辑/日期导航/展开/重命名确认取消比例统一，补充动作及分类选中 AX 标签。
- 时长输入四行对齐；分类下拉采用可见覆盖层，保持原生 Menu；菜单栏编辑时收起下一任务区域，表单高度 380pt。
- 展开计时主按钮共享 42pt 样式，提醒窗使用 Garden 配色；搜索空结果提示指向关键词/筛选。
- 合成实例实际走完 1 分钟专注 → 完成提醒 → 1 分钟休息 → 休息完成提醒 → 结束本组。
  提醒截图复拍说明与未验收边界见本轮检查文档。
- 临时 UI 检查菜单与窗口尺寸控制已全部移除，`App.swift` 无最终改动。
- `scripts/dev-run.sh` 全流程通过：214 领域 + 40 真实桥接 + 8 合成启动；Release + Automatic Personal Team + 严格签名通过。
  `/tmp` 新版已运行，`/Applications` 正式安装副本未覆盖；真实数据已逐条比对。

## 刚做完（2026-09-30，Claude Code 编译闸门：Drive 第三~六轮云端同步逐轮核验 + 安全锚点提交）

**分工变更（用户明确指令）**：云端 agent 负责改代码（git push 到 origin 或 Drive 直改工作区），
本地 Claude Code **只做编译验证与把关**——四套闸门 + Release 构建全绿才放行,缺陷报告不顺手修。
本 commit 曾是 Widget 开发前安全锚点；Widget 方向现已由用户取消，见上方「最新决策」。

**逐轮核验入库**（每轮都跑满 领域/桥接/构建/启动，全绿才继续）：
1. **弹层重设计 + 设计 token**：`Garden.surface/surfaceMuted/corner*` 统一两套 UI；
   `GardenPrimary/SecondaryButtonStyle` 替换系统按钮样式；空态换 `PixelSprout`（资源已确认存在）。
2. **待办清单（FocusTodo）**：`FocusState.todos` + `activeTodoID` + `FocusRecord.todoID`（后改 `seriesTodoID`），
   全部 `decodeIfPresent` 旧文件兼容；云端自带测试 174→204。
3. **数值输入行 + 🚬 彩蛋**：Stepper 换成 `GardenNumberInputRow`（直输+clamp+焦点回滚）；
   彩蛋仅 `@AppStorage` 驱动的 rest 菜单栏视觉,不碰业务逻辑；新增 `docs/USER_FEEDBACK.md`（匿名化规则）。
4. **主窗口扩写 + 收尾**：MainWindow 约 337 行新 UI；204→214。

**闸门抓到的唯一编译事故（已修+已转告）**：View.swift 用 SwiftUI `@FocusState` 属性包装器,
被本模块领域类型 `struct FocusState` 遮蔽 → `BUILD FAILED`。修复：`@SwiftUI.FocusState` 模块限定名。
**约定**：UI 代码凡用 SwiftUI `FocusState`/`$`投影,一律写限定名,否则同名领域类型一遮就挂。

**上轮评审意见被云端吸收**：`deleteTodo` 现清理 `activeTodoID`/`seriesTodoID`；AGENTS 不变量 #1
措辞已改为「计时逻辑不得直接读取隐式时钟,须显式 `now: Date`」（默认参数豁免成文）。
**未确认项**：`startWork` 的 `preparedTodoID` 在 no-op 路径是否仍会被无条件清掉。

**⚠️ Drive 元数据破坏（本轮 3 次）**：`dev-run.sh` 执行位被剥（100755→100644）、
6 个源文件权限降成 600——均恢复。**每轮编译前检查 `git diff --summary` 的 mode change 与 ls -l。**

**正式容器实录（读非写）**：一次 dev-run 被「专注记录尚未保存」退出闸门正确拦停（storageError 挂起,
未强杀,数据无损）；用户处理后再跑通过。盘上现为 1 记录（「hi」）+ 2 待办；9 月底 2 条旧记录消失,
是否用户手删**未确认**——备份快照可恢复,见「当前状态」表。

**未做/待人工**：待办列表、输入行、彩蛋、主窗口新布局的**观感**均未实机验收（无屏幕录制权限）,
用户目测中；`/Applications` 正式版未动,定版需另走安装流程。

---

## 刚做完（2026-09-30，Claude Code 项目迁入 + Drive 第二轮同步「分类颜色覆盖」核验集成 + 补测试）

**迁入**：项目从原位置整体移至 `~/Developer/番茄钟项目/TomatoBar`（本次会话工作目录）。
排查结果：无硬编码旧路径（scripts/xcodeproj/.vscode 全干净），`.git` 完整、远程配置未变，
旧位置已不存在第二份源码 —— **以本目录为唯一事实源**（用户明确指令）。基线复跑 174/35/8 全绿。

**Drive 第二轮同步到达**：工作区出现 4 个未提交文件（FocusCharts/MainWindow/State/View），
是分类颜色覆盖功能 —— `categoryStyles` 值扩展为 `symbol|index`，`@auto|index` 表示仅换色，
裸 symbol 保持旧表示（无迁移、旧 sessions.json 兼容）；RecordEditor 样式菜单拆成「图标」「颜色」
两级子菜单，图表/主窗口取色统一走 `Garden.color(_:styles:)`。逐条审阅：编码/解码边界自洽，
`@auto` 哨兵不误伤 `styleSymbol` 的别名回退，越界 index 由 `colors.indices.contains` 兜底。

**补测试 18 项（174→192）**：同步来的代码**一项测试都没带**，而 test.sh 只编译领域层 ——
新增断言钉住 `styleSymbol`/`styleColorIndex`/`composedStyle`/`hasStyleOverride` 的全部编码形态
（含 `star|nope`、`star|-1`、`star|1|2` 畸形值）与 editRecord/JSON 往返。
桥接 35 / 启动 8 复跑全绿；Release 干净构建 + 严格签名通过。**本轮未重新构建安装、未动正式版应用。**

**探针文件**：仓库根出现 `CHATGPT_DRIVE_BRIDGE_PROBE.txt`（ChatGPT 建，验证 Drive→本地反向同步，
已生效）。一次性验证物按惯例不入库，已移至仓库外的 `番茄钟项目/` 根目录；HANDOFF 此条即其归档。

**待人工目测**：颜色子菜单的实际观感（色名文案、checkmark 样式、两级 Menu 在 350pt 弹层里的
可用性）—— `test.sh`/bridge 编译不进眼，需 `scripts/dev-run.sh` 起新版看。

---

## 刚做完（2026-09-30，Claude Code 集成外部 AI 经 Drive 直改的 UI  redesign + 补齐缺失契约）

外部 AI（Gemini/其他，经 Google Drive"我的 Mac"同步项目）报告**直接改了 3 个文件**：
`View.swift`（弹层 Garden 化 + 编辑器"主分类"重构）、`State.swift`（`allCategories`）、
`MainWindow.swift`（编辑器入参改名）。用户贴入其报告，未 commit/push。

**核验结论**（先审后收，全部坐实才提交）：
- 改动叠在我 `60706a5` 之上，**未覆盖任何第三轮修复**：`freezeForCancel`、`expected:` 守卫、
  P16 `onChange`、`styleDelta`、P24/P27 相关注释逐一确认健在。
- **State.swift 没同步过来**（Drive 挂载点全盘搜索无镜像）：两个 UI 文件引用
  `state.allCategories`，工作区当时全量编译不过。它自称做过的两项验证（SHA-256 逐字节、
  `swiftc -parse`）都证明不了类型正确 —— parse 不查类型,而断链恰在跨文件契约上。
- 契约由我按"设计描述 + 两处调用点"重建：`allCategories` = 真正作为首标签出现的分类，
  大小写不敏感去重、与 allTags 同序、派生不落存储（无 Codable 变更、无迁移）。
  代码注释与测试均标注了重建出处；**若 Drive 版本之后出现，diff 再收敛**。
- 设计合规检查：「未分类」不入菜单（HANDOFF 已否决方案的约束保住了）、其他标签不再混入
  主分类菜单、style delta 协议与 P13/P19 未破坏、`未分类` 时图标入口禁用带提示。
- 新增领域测试 5 项（169→**174**）钉住 allCategories/allTags 语义分界。

**变异检验与一次事故记录**：把"只取首标签"换成全标签 → 被抓；反向污染 `allTags` → 也被抓。
事故本身值得记：**恢复变异用的 `replace()` 把无关的第二处同字文本一起改了，误伤 `allTags`
后测试竟仍全绿**（消费路径没被覆盖到）—— 新增的 allTags 对比断言把这条路焊死后，同型
破坏现在必被抓。教训：变异串必须全文件唯一，恢复后 diff 确认，而不是只信测试绿。

**未做/待人工**：本次视觉重构（米白弹层、非系统 Tab、图标即菜单、Dark Mode 强制 light）
纯观感项，`test.sh`/bridge 编译不进眼 —— **用户需构建安装后目测**，重点：Dark Mode 下弹层
是否还与主程序一致、图标角标会不会显得拥挤、34pt 图标按钮的可点性。本轮**未重新构建安装**。

**同轮补充：新增 `scripts/dev-run.sh` 统一开发闭环**（外部 AI 建议的 killall+build+open
三步脚本不可原样用,原因见 AGENTS 命令节——进程名带空格、CODE_SIGNING_ALLOWED=NO 打死沙盒、
强杀绕过退出闸门）。脚本改为:AppleEvent 优雅退出（有未落盘记录会被闸门拦下并**中止不强杀**）
→ test.sh 闸门 → scripts/build.sh（ad-hoc 签名+严格校验）→ 从 /tmp 产物启动,容器数据共用。
已端到端实跑一次：旧实例（/Applications, pid 12930）退出 → 174 全绿 → BUILD SUCCEEDED →
新版从 /private/tmp 启动,sessions.json（673B）原样。**当前菜单栏跑的就是最新构建,可直接目测新 UI。**

## 刚做完（2026-09-29，Claude Code 修外部 Code Review 第三轮 P24–P27 + P16 + 文档清理）

用户贴入第三轮外部评审（对 P19–P23 复核闭环后提出的新四项 + 文档漂移）。**逐条对照源码核实全部成立**
后才动手，按报告建议顺序 P24 → P25 → P26 → P16 → 文档，P27 随代码同轮。明细在 BACKLOG P24–P28。

- **P24**：三处写成功路径统一 `lastFailedSave = .distantPast`；`private(set)` 暴露给桥接断言清零。
- **P25**：新增 `TBTimer.freezeForCancel()`（前置 phase 守卫 + pause 后复查），弹层/展开两入口的
  「取消专注」改为返回 true 才开框。
- **P26**：`FocusState.editRecord` 加 `expected` 快照守卫（name/tags 不符抛 `concurrentEdit`，
  守卫在所有写入之前，style delta 也不许落地）；两编辑器入口传打开快照。
- **P27**：「结束本组」仅 `storageError == nil` 才关窗，提醒面板错误行加「重试保存」；
  `startRest` 那段"结束本组=显式丢弃"的失实注释重写。
- **P16**：两视图 `onChange` 挂共享记录列表重算筛选；弹层谓词统一进 `categoryFilterStillMatches`。
- **测试**：领域 160→**169**、桥接 22→**35**、启动 8；Release 构建 + 严格签名通过。
- **变异检验**：M1/M2（漏清退避）、M3/M5（守卫删除/弱化）、M7（freeze 前置守卫删除）全部被抓；
  **M4（到点后不再复查）在桥接真实时钟下不可达**（startWork 最短 60s，探针造不出到点瞬间），
  依据语义由领域测试钉住，UI 路径留人工验收 —— 已在 BACKLOG 如实登记，未冒充全覆盖。
- **文档一致性**（报告工程项）：AGENTS/CLAUDE/HANDOFF 的测试计数、HEAD、仓库可见性（GitHub API
  实测 **public**）、P1/P2/P8"未合入生效路径"过时表述，全部对齐现况。AGENTS 红线改为
  "public 下不得提交真实个人数据，可见性变更需用户决定"。
- **遗留（人工验收，勿当已验证）**：00:00 连点取消（P25 末行复查）、两窗并发编辑拒绝提示（P26）、
  断盘点「结束本组」面板不关（P27）、跨窗筛选自动回落（P16）。
- **仓库可见性已由用户确认**：本轮文档核对时发现仓库已由私转 public —— 原 AGENTS 红线曾写"私有、
  含真实个人使用数据、勿改可见性"；向用户求证，明确答复 **「我是本人自愿公开」（2026-09-29）**。
  红线按 public 现状的改写成立；后续变更仍需用户明确决定。
- 本轮**未重新构建安装应用**，改动只到构建验证;已安装仍是前轮 3.9.0 产物。

## 刚做完（2026-09-29，Claude Code 修外部 Code Review 第一批+第二批）

用户贴入外部评审（自带 P1–P12 编号，与 BACKLOG 冲突已重编为 P16–P23，映射见 BACKLOG 该节引言）。
**先逐条对照代码核实再修**：第一批 3 条全部坐实。

- **已修**（提交 `033ec69` / `0bcf00d` / `fcd3466`，明细与修复方式都在 BACKLOG P19–P23）：
  图标移除差集的双 Optional 坑（P13 修复体内的次生 bug，桥接 +2 项回归）、
  保存失败 4 次/秒重试风暴（30s 退避）、完成未落盘可进休息（startRest 补门槛，桥接 +5 项真实链路回归）、
  取消确认框到点竞态（开框先冻结钟，「继续专注」恢复）、CI 补跑 bridge + launch-context
- **测试基线**：领域 160 / 桥接 22 / 合成启动 8
- **未修，留在 BACKLOG**：P16 跨窗筛选过期（需跨视图失效通知，小改造）、P17/P18 低危登记
- **报告建议中已拒绝的**：PersistenceState 三态机本轮用最小门槛替代（长期方向认可，已写进 P21 修复方式）；
  整数倍像素尺寸建议不成立（番茄静态化后源图实测无均匀网格，见上一轮记录）
- **CI 首验**：run 36581862625 全部 7 步绿，含新增两步（P23 已闭环）；
  桥接在 CI 全新 runner 上成功创建 QA13 目录树，此前「理论可行」的猜测已被真实运行证实

## 刚做完（2026-09-29，Claude Code 实施「取消专注」+ 行内删除（用户反馈轮））

用户转达两条反馈：① 开始后没法直接取消——只能"结束并记录"，必然留下"提前结束"记录再删；
② 删除要 3 步（⋯ → 删除记录 → 确认）。产品决策经 AskUserQuestion 确认：
取消=直接丢弃不留记录（带轻确认）；删除=悬停垃圾桶+**保留**确认弹窗（3→2 步）。

- **领域层**（`State.swift`，stop 之后）：新增 `cancel(at:)`——只处理 `.work`（含 paused，
  因为 paused 只是标志位），丢弃 segments/startedAt、**不动 rounds**（取消不算完成轮次）、
  置 checkpoint=now。非 work 态 no-op。与 stop 的差异全在"不落记录、不清轮次"
- **桥接**（`Timer.swift`）：`cancel()` 走 `change{}`（persist+updateStatus）；
  **不受 storageError 门槛限制**（用户要的是逃离当前态；loadFailed 时内存本来就是 idle，天然 no-op）
- **UI 三个入口**：popover「结束并记录」旁 + ExpandedTimer 同位置，均只在 `.work` 显示；
  共用 `cancelFocusMessage`（`View.swift`，RecordEditor 上方）；确认弹窗复制既有删除 alert 的
  键盘安全模式（「继续专注」= role .cancel + cancelAction；「放弃这段」= destructive）
- **行内删除**（`MainWindow.swift` recordList）：悬停显示垃圾桶（opacity+allowsHitTesting 同步，
  空间常留防行抖动），动作就是现成的 `pendingDelete = record`——确认/commitDelete/clearStaleFilter
  全复用，**零新删除逻辑**；⋯ 菜单原样保留（编辑入口 + 键盘/VoiceOver 替代路径）
- **TimerCard 折叠态不加按钮**（避免挤），展开即有
- **测试**：领域 153→**160**（cancel 丢弃/幂等/paused 中取消/取消后重开/rest 忽略/rounds 保留
  与 stop 对照）；桥接 12→**15**（真 TBTimer：start→cancel→无记录、rounds 保留、落盘为干净 idle）

**UI 部分未经人眼验收**（test.sh 编译不进 UI 层，老规矩）：垃圾桶悬停、两处取消弹窗、
放弃后弹层/展开卡回到空闲态——构建安装后需人工点一遍。

### 反馈落地后的样式返工 + 番茄静态 hotfix（同日，用户已目测通过）

首轮取消/删除（`8c3310d`）经用户目测多轮返工，最终形态与教训：

- **按钮布局**：弹层与展开倒计时统一为「英雄+副行」——暂停/继续大号满宽一行，
  结束并记录/取消专注两个等宽描边按钮并排。**macOS 陷阱：`frame(maxWidth:.infinity)`
  加在 Button 上不撑胶囊只撑透明外框，必须把 frame 放进 label 的 Text 里**（代码内已留注释）
- **展开倒计时去掉固定高度**（540×460 → 只锁宽 540）：两行按钮内容超过 460，
  固定 frame 把底部说明文字裁到圆角上；改内容自适应后目测正常
- **番茄呼吸动画已删除**（外部 Codex 分析 + 逐条核实）：`scaleEffect 1±1.2%` 每 0.16s
  对硬边缘像素画做非整数缩放，nearest-neighbor 边缘跳像素。**核实修正了分析的一处错误建议**：
  实测三张源图均为 1254×1254 画布、像素块宽 3/4/5/6 混排，**不存在可对齐的 sprite 网格**，
  「改整数倍尺寸」建议不成立；38/44/110 维持。番茄改纯静态 Image（不进 TimelineView），
  植物保留 ±1.8° 基部摆动，门控不变
- **遗留设计问题（未动）**：植物动画门控只绑窗口可见/暂停，不绑计时阶段（空闲也在摆）——
  属 V1.2 既有设计语言，外部分析视为"行为随机"，改不改是产品决策
- **运维教训**：`test-bridge.sh` 复用上次 build 产物、**不重建 app**（AGENTS 注释的
  "先 build.sh" 是要人先跑）；本会话曾因此装过一次不含新功能的旧二进制

## 刚做完（2026-09-29，Claude Code 建 GitHub Pages 下载落地页）

用户要求：一个带直接下载按钮的介绍页；README/宣传图改用"以前测试数据"的截图（空态太素）。

- **宣传图来源**：`docs/design-v1.2/qa/day-native.png`（V1.2 时代 QA13 原生窗口实拍，
  14 段 / 5小时10分示例数据）。该图左上角有系统窗口管理悬浮控件残影，
  用 PIL 以标题栏底色硬替换 `x<160, y<60` 区域清除（4 轮迭代，逐块检查确认干净）。
  鼠标残留在"暂停"按钮处，判定为可接受未处理。
- 替换根目录 `screenshot.png`（README 封面）；README 加"官网"徽章 + 截图下注明"示例数据"。
  历史验收图（design-v1.2 下的 qa 原图）**未改动**，只改了产物副本。
- **`site/`**：单文件 `index.html` + `hero-day.png` + `icon.png`。视觉沿用 Garden 配色
  （paper/ink/red/muted 取自 `FocusCharts.swift`）。下载按钮为静态兜底链接（v3.9.0 完整 URL）
  + JS 从 GitHub API `/releases/latest` 动态刷新版本、链接与体积——**发新版无需改页面**；
  API 失败（限流等）时兜底链接仍可下载。
- **Pages**：分支 + `/site` 路径方案被 API 拒（只允许 `/` 或 `/docs`），改为独立孤儿分支
  **`gh-pages`**（站点文件在其根目录，与开发分支历史无关）。
  **以后更新官网：改 `site/` 后跑 `scripts/deploy-site.sh`**（幂等，临时 worktree 同步 site/→gh-pages，
  不碰工作区；无变更时 no-op，分支缺失时自动创建）；
  仓库 homepage 字段已设为 `https://mikilolipop.github.io/TomatoBar-Personal/`
- 遗留：社交预览图仍是空窗版，可基于 `site/hero-day.png` 重新生成一张供网页端换

## 刚做完（2026-09-29，Claude Code 发布 V1.3 GitHub Release + 下载包）

- **universal 构建**：`ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO` 另跑一次 Release 构建
  （`/tmp/TomatoBar-universal-build`），lipo 确认双架构、`--deep --strict` 签名通过。
  项目默认 `scripts/build.sh` 只出 arm64，**尚未把 universal 参数并进 build.sh**（待定夺）
- **打包**：`/tmp/TomatoBarPersonal-3.9.0.dmg`（hdiutil UDZO，含 Applications 拖拽位，
  CRC 校验 + 挂载实测）与 `.zip`（ditto 保元数据），SHA-256 见 Release 正文
- **tag `v3.9.0`**：沿用上游内部版本号命名（上游历史 tag 占用了 v1.x–v3.6.1，
  `v1.3` 会撞名）；对外标题 `TomatoBar Personal V1.3 (3.9.0)`
- **GitHub Release 已创建**：挂 dmg + zip 双附件，正文含下载表、Gatekeeper 处理、
  校验和、本版新增/长期特性/质量/已知未修；README 头部加「下载 V1.3」徽章、
  安装一节改为 Releases 优先 + 源码构建保留
- 版本对外 V1.3 / 内部 3.9.0 双轨并写在 Release 与 README，避免后续混淆

---

## 刚做完（2026-09-29，Claude Code 开源准备：README 重写 + 封面截图替换）

用户计划公开此仓库，要求美化 GitHub 侧内容。

- **README.md 全部重写**为个人 fork 定位（中文、开源仓库口吻）：徽章（CI/macOS 12.3+/Swift/MIT）、
  功能一览、版本表（V1.0=3.7.0、V1.1=**3.7.1**、V1.2=3.8.0、V1.3=3.9.0，已逐一对照更新说明核实）、
  源码构建与 Gatekeeper 说明、开发入口、`tomatobar-personal://startStop`、上游 MIT 致谢
- **删除了"TomatoBar.log 事件日志"段落**——grep 确认个人版源码里不存在该写入，这是上游描述，不可照搬
- **根目录 `screenshot.png` 由上游旧界面（带 Sounds 页）替换为个人版 V1.3 概览空态截图**
  （用户提供，2502×1878，零记录零时长，无个人信息）
- 开源前隐私自查：无 secrets（`DEVELOPMENT_TEAM` 为空、CI 不用密钥）；
  QA 截图与备份图在 `.gitignore` 内不会发布；历史提交仅含 noreply 公开邮箱；
  `export_options.plist` 无账号信息；`main` 分支为冻结上游基线
- **GitHub 元信息已用 gh CLI 直接设置完成**（会话后半段从 Releases 装了 gh 2.101.0 到 `~/bin/gh`，
  复用钥匙串里已有的登录态，token scopes 含 repo）：
  Description（中英双语）、10 个 topics 均已生效；
  仓库**不是 GitHub fork**（无父仓库横幅），默认分支已是 `feature/personal-focus`
- **社交预览图无法用 API 设置**（`/social_preview` 端点 404，属网页专属）：
  已生成 1200×630 成品在 `/tmp/og.png`（完整窗口+白边），待用户在
  Settings → General → Social preview 手工上传
- **未转 public**——发布开关留给用户

## 给用户的设置建议（GitHub 网页 Settings → General）

- ~~Description、Topics~~ 已通过 gh CLI 设置完成
- Social preview：上传 `/tmp/og.png`（已生成，1200×630）；若 /tmp 被清，
  可用 `sips -z 610 813 screenshot.png --out /tmp/og2.png && sips --padToHeightWidth 630 1200 --padColor FFFFFF /tmp/og2.png --out /tmp/og.png` 重新生成
- 转 public 前建议：打 `v1.3` tag 并在 GitHub Releases 附上 .app（用户决定中）
- gh 装在 `~/bin/gh`，不在默认 PATH；要用可直接 `~/bin/gh …`，或在 `~/.zshrc` 加 `export PATH="$HOME/bin:$PATH"`

---

## 刚做完（2026-09-29，Claude Code 修主窗口最小尺寸失效）

用户报告：主窗口缩小到某个尺寸以下后内容不再自适应，而是被裁切（番茄图标被切一半）。

**根因**：`App.swift` `showMainWindow()` 里 `contentMinSize = 920×740` 设在
`window.contentViewController = hosting` **之前**，而赋值 `contentViewController` 会用
视图控制器自己的最小尺寸覆盖窗口 `contentMinSize`；又因 `hosting.sizingOptions = []`
禁掉了尺寸传播，覆盖后最小尺寸≈0，920×740 从未生效。窗口因此能缩到 SwiftUI 布局地板
（约 900pt 宽）以下，此时定宽内容无法压缩，只能居中溢出被裁。

**修复**：把 `window.contentMinSize` 移到 `contentViewController` 赋值之后重新设置，
并加注释说明该 AppKit 陷阱（代码里已有防回归注释）。`scripts/test.sh` 153 项全绿。

**验证**：新构建已安装并运行（替换 3.9.0 旧产物）。实测把 autosave frame 写成 500×400，
重启后恢复被钳制为 920×772（内容 920×740 + 标题栏），且正常写回 autosave。
注意：System Events 的 AX 强制 resize 会绕过 minSize（曾污染 autosave 为 600×714，已恢复），
不能用它测试最小尺寸；拖拽路径与 frame 恢复共用同一 clamp 逻辑，以此为准。

### 第二轮：上一段的结论不完整，仍有路径能绕过

用户复现后反馈"依旧会有"，实测窗口被拖到 **368×415**，内容照样被裁。

**上一轮的判断哪里错了**：`contentMinSize` 只约束**用户拖拽边缘**和**frame 恢复**两条路径。
把窗口缩小到 368×415 走的是另一条路（第三方贴边工具、macOS 的窗口磁贴、
或任何直接 `setFrame` 的调用方），这类路径**根本不受 `contentMinSize` 约束**，
所以我上一轮"拖拽与恢复共用同一 clamp"的结论虽然成立，却漏掉了这个更大的入口。

**第二处修复**（`App.swift`）：把尺寸地板从"依赖 AppKit 约束"改为"delegate 主动兜住"。
`windowWillResize` 钳制将要应用的新尺寸，`windowDidResize` 在窗口已经被改小之后
再纠回地板；地板值统一走 `mainWindowMinContent` 常量。全屏/Split View 直接放行
（那种尺寸归系统管，硬抢会来回抖动）。

**验证**：对运行中的实例做 AX 强制 `set size {500,400}`，窗口被自动纠回
**920×772**，autosave 同步写为 `320 75 920 772`。`scripts/test.sh` 153 项全绿，
Release 构建 + 严格签名通过，已安装运行。

**仍未做**：没能在本机确定到底是哪个缩窗入口（用户是手动拖的还是用了贴边工具），
所以无法断言 delegate 之外没有别的漏口；现在的兜底是事后的，窗口会有一帧被裁再纠回。
若用户后续报告仍会裁切，需要先问清缩窗方式再排查。

### 第三轮：用户嫌最小窗口太大，下调为 780×620

用户确认兜底生效（强制缩窗会被弹回），但要求最小尺寸再小一点。

- `mainWindowMinContent` 920×740 → **780×620**（`App.swift:25` 单点常量）
- 图表行 `.frame(height: 280)` → `.frame(minHeight: 170, idealHeight: 280, maxHeight: 280)`，
  FocusChart 本身三个视图全是 GeometryReader 自适应（日=可滚动、周=柱高随高度、月=格高钳制），
  摘要面板固定 340 + 间距 36 后图表仍拿 ~300pt；纵向固定件合计 + 170 图表 ≈ 620，成立
- 实测：强制 `set size 500×400` → 弹回 **780×652**（=620 内容 + 32 标题栏），写回 autosave

**新的工具认知（重要，影响以后所有 UI 自动化）**：
主窗口的 SwiftUI 内容在 System Events 里只暴露成**一个不透明 AXGroup**（=内容区本身），
`entire contents` 递归计数为 0，枚举不到内部按钮/文本。所以"AX 扫描无溢出"只能证明
容器级不越界，**内容级视觉验收仍然只能人眼**（与本文顶部"没有屏幕录制权限"一致）。
本轮内部是否裁切未获机检证据，待用户目测；若用户报"周/月视图在最小尺寸下挤坏了"，
优先怀疑对象是图表行 minHeight 170 的压缩下限与月份网格 `cellHeight` 钳制。

---

## 刚做完（2026-09-29，Claude Code 定版 V1.3）

用户决定：先把做完的功能定稿成能用的版本，剩余问题（P1/P2/P8 候选补丁、P3、P10/P11/P15）
不在本轮范围内解决，也不阻断定版。

- `MARKETING_VERSION` 3.8.0 → **3.9.0**（`project.pbxproj` 两处）；`MainWindow.swift`
  设置面板底部版本标签同步改为 `Personal · V1.3`
- 新增 `docs/V1.3更新说明.md`：本版新增功能（删除记录、分类入口、分类图标可选、
  存储读盘恢复、记录行精简）、统计口径、数据兼容性、**以及明确列出本版未修的已知问题**
  （不粉饰成"全部完成"）
- `README.md` 顶部加 V1.3 引导条
- 复跑 `scripts/test.sh`（153 项）、`scripts/build.sh`（Release clean build + 严格签名）通过
- **构建产物安装到 `/Applications`，已启动**（版本 3.9.0，安装前后均校验签名）
- 提交 `6ff1819`，推送 `origin/feature/personal-focus`
- 本次定版**没有动真实用户数据**，没有新增或修改代码逻辑（只改版本号和文档），
  P12/P13/P14 的实际修复在上一个提交 `996cdf8` 里，此处不重复计入

---

## 刚做完（2026-09-29，Codex 第二轮）

- 逐文件复核 State / Log / Analytics / Timer / View / MainWindow / FocusCharts / App / Notifications。
- 解码实现与普通 ASCII 样式规范化通过；3 个遗漏以 P12–P14 写回 BACKLOG，附可独立运行的合成探针。
- 保留已验证的删除/分类生产逻辑；未因静态疑虑重写 RecordEditor 或持久化格式。
- tests 96 → **138**；新增 `test-bridge.sh` **12 项**，链接真实 SwiftPM 依赖与 UI/桥接源码，仅把 @main 入口移除以运行检查。
  无 Mock TBTimer；验证写失败不丢内存、重复删除不误删、图标单独修改仍发 history 通知。没有 UI 点击。
- 先写 `docs/V1.3验收清单.md`，再实施 App.swift + LaunchContext.swift 的 P1/P2/P8 候选补丁。
  新增 `test-launch-context.sh` **8 项**；同步观察 willFinish/didFinish，已确认的登录标记不被后续 nil 覆盖。
- `scripts/build.sh` clean Release 成功，严格签名检查通过；未安装、未重启正式应用、未登记 QA 登录项。
- `docs/分类视觉设计.md`：保留 categoryStyles 字符串，另增可选 categoryVisuals、资源/旧值/自动回退、增量提交与无脚本兼容。
- 未完成：真人登录、Dock/UI 焦点、Return/Esc、popover、VoiceOver、最大文字/小窗滚动、图标恢复自动。
  编译真实视图做离屏缓存时有文字缺失，舍弃该结果，不写成视觉验收通过。
- 没有翻案或重提已否决方案。仅纠正 AGENTS 对“SwiftUI 不能用 swiftc 测”的过强表述：可以链接依赖测桥接，仍不能据此声称 UI 已验收。

---

## 刚做完（2026-09-29，Claude Code 修 Codex 评审发现的 P12–P14）

Codex 评审（`a9939b5`）抓出我上一轮代码里三个已复现的 bug，全部成立，已修：

- **P12 Unicode 图标失配**：`caseInsensitiveCompare`（标签规范化）与 `lowercased()`
  （样式键）是两套不等价的等价关系，`Straße`/`STRASSE` 比较相等但折叠不同，
  导致从草稿拼写写入的覆盖在标签被规范化后查不到。修：落盘时按规范名重写键 +
  解析时别名回退（`FocusState.styleSymbol`）。
- **P13 双编辑器整图覆盖**：编辑器打开时抓全量样式快照、保存时整张提交，
  两个入口（主窗口 sheet / 菜单栏 popover）同时存在时后保存者抹掉先保存者。
  修：只提交 delta（`[String: String?]`，nil=移除），服务端合并。
- **P14 概览筛选残留**：清理失效筛选用 `hasTag`，但概览按**首标签**筛选；
  最后一条主分类记录被改分类后，旧标签作为次标签仍在 → 筛选不清除 → 概览空列表。
  修：谓词移入 `FocusState.categoryFilterStillMatches(_:primaryOnly:)` 并入领域测试。

测试 96 → **153**。四个变异（删别名回退／删规范名重写／整表清空代替合并／概览误用
hasTag）全部被抓。

**P14 的实机复验失败两次后放弃，原因值得记录**：概览分类筛选按钮在辅助功能树中
**没有任何名称**（P15，V1.2 既有缺陷），自动化无法按名定位，只能靠位置猜，
两次「验证通过」都是前置条件没成立的空转（筛选根本没生效就断言行数）。
发现方法是**先断言前置条件**（筛选后行数应为 1），不满足就中止 —— 否则会报告一个
假的 ✅。谓词改入领域层后，这个 bug 的正确性不再依赖 UI 自动化。

键盘行为实测矩阵见 BACKLOG：`.cancelAction` 下 Esc=取消、Return 无反应；
`.defaultAction` 下 Return=取消、Esc 无反应。保留 `.cancelAction`。
之前「destructive 保证不是默认按钮」的说法已纠正为实测结论。

**用户已在生产环境亲手验证删除功能**：那条 1 秒误触记录在 09:54→10:36 之间
通过新版 UI 被删除（快照比对确认），非数据丢失。

Codex 本轮另交付：任务二设计说明 `docs/分类视觉设计.md`（保留 SF Symbol 字符串、
另加可选像素描述、旧值兼容与回退）；任务三 P1+P2+P8 候选补丁
（`TomatoBar/LaunchContext.swift`、`App.swift` 改动）与 `docs/V1.3验收清单.md`。
**候选补丁尚未实机验收**：真实登录、Dock/焦点交互需用户按清单执行。

---

## 刚做完（2026-09-29，Claude Code 修三处 UI 重复 + 分类图标可手动选）

用户对上一轮的界面提出两处实质批评，均成立，均为我照规格逐字实现、没有发现规格条目在
同一界面上互相冲突所致：

1. **记录行铅笔与 ⋯ 菜单功能重复**，且表头还写了一句图例「铅笔编辑，⋯ 可删除」。
   → 删掉铅笔，⋯ 菜单保留「编辑记录／删除记录」；表头只留「按时间顺序」。
   用户已确认此形态（选项「只留 ⋯ 菜单」）。
2. **编辑器里两个下拉内容完全相同**：分类菜单的「已使用的分类和标签」组
   与「选择已有标签」菜单都列 `availableTags`。
   → 删掉「选择已有标签」。想复用已有标签作为次标签，直接在输入框键入即可，
   `normalizedTags` 会按大小写不敏感归一到既有写法。
3. **顺带发现的第三个问题**：截图里三块日视图色块图标完全相同 ——
   `Garden.symbol` 只认 7 个硬编码名字，其余一律落到同一个网格图标，
   预览和色块因此毫无信息量。→ 未命名的分类改为按名字哈希取 10 个不同的
   fallback 图标（与颜色共用同一个 FNV-1a），七个命名分类和「未分类」不变。

**新需求：分类图标可手动选**（用户在「自动派生 / 手动选图标 / 图标+颜色都可选」中
选了中间项）。实现：

- `FocusState.categoryStyles: [String: String]`，键为小写分类名，值为 SF Symbol 名。
  是**展示元数据**，不是平行分类字段 —— 首标签规则不变
- **向后兼容是承重墙**：旧 sessions.json 没有这个键，合成 Codable 解码会把缺键当失败，
  而本应用把解码失败表现为「文件损坏并锁死全部计时」。因此 `FocusState` 手写
  `init(from:)`，新键用 `decodeIfPresent`。测试会剥掉该键后断言仍能解码；
  把 `decodeIfPresent` 换成 `decode` 的变异会以**正是那个会锁死应用的 keyNotFound** 失败
- 声明该 init 会抑制隐式成员初始化器，首次构建即让所有 `FocusState()` 调用点报错。
  已补显式 `init()` 并加注释 —— 这类东西下次改动很容易再悄悄弄坏
- `editRecord` 的 `categoryStyles` 参数默认为 nil：改名改标签不碰 override；
  编辑器在**同一次原子写入**里提交图标选择，取消则一并丢弃
- 测试 90 → **96**

UI 验收（QA13 实机）：调色板列出 16 个带中文名的图标 + 「恢复自动图标」；
给「材料力学」选「星星」→ 落盘 `categoryStyles = {"材料力学": "star"}`；重启后仍在；
**正式版那份完全没有 categoryStyles 键的 sessions.json 在新构建下正常加载运行**。

未验证：「恢复自动图标」的点击本身 —— 调色板菜单在辅助功能控制下打不开
（与 P10 同一类 SwiftUI 引用失效），那一行 `removeValue` 记为未验证，见 BACKLOG P10。

---

## 刚做完（2026-09-28，Claude Code 实施「删除记录」+「分类入口清晰化」）

### 代码改动

**领域层（可测）**
- `FocusState.deleteRecord(id:)`：按 UUID 删除，**只动 `records`** —— 计时、暂停、轮次、
  休息安排不受影响是结构性保证，不靠事后恢复
- `FocusRecord.tags(withPrimaryCategory:in:)`：切换分类 = 把选中标签移到首位，其余保留并按
  大小写不敏感去重。**空分类是 no-op 而不是清空标签** —— 「未分类」只是空标签列表的显示形态，
  不作为可选项提供，因为清空全部标签会摧毁这个方法要保护的其他标签

**桥接层**
- `TBTimer.deleteRecord(id:)`：镜像 `editRecord` 的**先落盘成功再更新内存**。
  保存失败时**故意不设 `storageError`** —— 因为 `state` 只在写成功后才赋值，内存与磁盘仍然一致、
  没有未保存内容；设了会让 `hasUnsavedChanges` 变真并因一次没发生的删除阻止退出

**UI 层**
- `RecordEditor` 重写：`onDelete` 闭包、红色「删除记录」+ 确认弹窗（`role: .destructive`
  使其不为默认按钮，Esc 绑定取消）、**始终显示**的「统计分类」区（含图标+颜色实时预览、
  已使用/建议两组去重菜单、自定义分类输入）、「其他标签」区、说明文案
- **主标签刻意不出现在「其他标签」的可移除列表里** —— 否则移除操作会静默改变统计归属
- 主窗口记录行加 ⋯ 菜单（编辑记录／删除记录），**保留铅笔入口**
- 两处删除路径共用 `RecordEditor.confirmationMessage(for:)`，文案不会分叉
- `Garden.suggestedCategories` 集中管理建议分类，`color()` 改用它（**顺序 load-bearing**）
- 日视图提示改为「点击色块，编辑名称、分类和标签。」；记录区提示改为「铅笔编辑，⋯ 可删除」
- 编辑器改为 ScrollView + 固定底栏；popover 标签区 270→320pt、sheet 350→430pt
  （新增内容所需，**这是本轮唯一的既有布局尺寸调整**）

**未做**（按规格）：批量删除、回收站、整库清空、像素插画、素材生成依赖、完整的图案/颜色自定义管理器。
未动 P1–P7。

### 测试

61 → **90 项**。新增覆盖：按 UUID 删除且顺序不变、未知 ID 抛 `missingRecord` 且列表不变、
删除后统计正确、分类随最后一条记录消失、删除跨 save/load 持久、
**删除不改变 phase/paused/rounds/remaining/deadline/name/segmentStart/startedAt**、
复制体变更不影响原体（这是「先落盘再更新内存」安全的根据）、不可写目标确实抛错、
分类切换的首标签规则 8 种情形、`category` 取首标签与空标签显示「未分类」。

变异检验 6 个，**全部被对应断言抓到**：按下标 0 删除、顺手清零 rounds、
不去重、追加到末尾而非首位、大小写敏感去重、空分类清空全部标签。
其中两个 perl 变异**注入失败**（转义问题），已改用 python 字面替换重做 —— 未把注入失败当成「没抓到」。

### 隔离环境 UI 验收（QA13，实机操作，非静态分析）

环境：`PRODUCT_BUNDLE_IDENTIFIER=com.dilyar.TomatoBarPersonal.QA13` 单独构建，
容器与正式版完全隔离；灌入 6 条合成数据（含 45 秒无标签记录、1 条提前结束记录、6 个分类）。
**验收前已快照正式版 sessions.json，验收后逐条比对：ID／名称／标签／时长／完成状态全部一致。**

已验证 ✅

| 项 | 实测结果 |
|---|---|
| ⋯ 菜单 | 菜单项为 `[编辑记录] [删除记录]`，6 行各有一个 menu button |
| 确认弹窗文案 | `删除这段专注记录？`／`「建模作业」`／`2026年9月28日 11:00 · 专注 20分钟`／`删除后，这段专注时长将从统计中移除。` —— 名称、日期、时长、说明齐全 |
| 取消路径 | 弹窗关闭、数据仍 6 条、`建模作业` 仍在、界面仍 `6 段 / 1小时55分` |
| 真删除 | 数据 6→5、`建模作业` 移除、剩余 5745 秒 |
| 统计即时刷新 | **无需重启**，界面立即变 `5 段 / 1小时35分`（两处「段」计数同步） |
| 分类联动 | 删除后 `建模` 从「已使用」消失并回落到「建议分类」组，证明 `allTags` 已更新 |
| 分类选择器分组 | `已使用的分类和标签`：材料力学/数学/学习/英语/阅读；`建议分类`：建模/编程/写作 —— **已使用者被去重排除** |
| 统计分类始终可见 | 无标签记录 `误触测试` 的选择器 `name = [未分类]`（规格二.1） |
| 说明文案 | `统计分类决定图表归属和图标；其他标签用于搜索和筛选。` 逐字一致（规格二.4） |
| 分区呈现 | `统计分类` 与 `其他标签` 为两个独立小节，各有标题（规格二.4） |
| 首标签规则（UI 端到端） | `英语听力` 原 `['英语','学习']`：切换前其他标签区只显示 `[学习]`（**主标签不在可移除列表**）→ 选 `学习` → 分类变 `学习`、其他标签区变 `[英语]`（**旧首标签降级保留未丢失**）→ 保存 → 落盘 `['学习','英语']` ✅ |
| 自定义/建议分类落盘 | `误触测试` 选 `编程` → 落盘 `tags=['编程']` |
| 重启持久化 | 重启 QA13 后仍 `5 段 / 1小时35分`，`建模作业` 不存在，行2 显示 `学习 · 英语`，行4 显示 `编程` |
| 秒级与未分类渲染 | 行5 `误触测试 ¦ 未分类 ¦ 45秒`（`focusDuration` 的 `<60` 分支）；行6 显示 `提前结束` |
| 小时分支渲染 | 汇总 `1小时55分` → 删除后 `1小时35分`，**`focusDuration` 的小时分支首次在真实 UI 中确认** |
| 新提示文案 | `每一块是一段专注，按时间排列。点击色块，编辑名称、分类和标签。` 与 `按时间顺序 · 铅笔编辑，⋯ 可删除` 均正确渲染 |

未验证 ❌（**不要把上面的通过当成全部通过**）

- **P10 菜单栏 popover 的删除入口**：状态栏项只支持 `AXPress`，执行后 popover 不出现；
  按实测坐标 `click at {876,16}` 同样无效。popover 用的是同一个 `RecordEditor`，
  特有代码只有 4 行 `onDelete` 闭包且已编译通过，但**没有实机点过**
- **P11 分类选择器的 VoiceOver 读屏结果**：`description = [向下移动]`（chevron 图标）
  覆盖了我的 `accessibilityLabel`，且 AX `name` 在不同时刻分别读到 `未分类` 和 `统计分类：英语`，
  **不稳定**。无读屏环境，无法判断实际体验
- **视觉层面全部未验证**：本机无屏幕录制权限，`screencapture` 失败。
  图标+颜色预览是否真的渲染、布局是否拥挤、popover 320pt 与 sheet 430pt 是否合适，
  **全部只验证了辅助功能树结构和落盘数据，没有看过一眼**
- 删除失败路径（磁盘写失败时的错误提示）未做 UI 复现，只有领域层测试

### QA13 复现方式

```sh
xcodebuild -project TomatoBar.xcodeproj -scheme TomatoBar -configuration Release \
  -derivedDataPath /tmp/TomatoBar-QA13-build \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  PRODUCT_BUNDLE_IDENTIFIER=com.dilyar.TomatoBarPersonal.QA13 ONLY_ACTIVE_ARCH=NO build
# 数据路径：~/Library/Containers/com.dilyar.TomatoBarPersonal.QA13/Data/Library/Application Support/TomatoBarPersonal/sessions.json
```

**不要覆盖 `PRODUCT_NAME`** —— 会与 LaunchAtLogin 的登录辅助 bundle 冲突。

---

## 刚做完（2026-09-28，Claude Code 实施 P9 + P7）

**P9 — 重试按钮（`e69be32`）**

- `retrySave()` → `retryStorage()`：读失败时走新增的私有 `reload()` 重新读盘，写失败时重试保存；
  `storageRetryTitle` 相应显示「重新读取」/「重试保存」
- 选择**让按钮真正可用**而不是隐藏它。`loadFailed` 阻止 `persist()` 覆盖损坏文件的保护完全保留，`reload()` 只读不写
- 实施前先逐个核验写入口，确认 `loadFailed` 期间 `phase` 恒为 `.idle`、内存中无可丢失数据 ——
  这是 `reload()` 安全的全部前提，已写进代码注释
- 两个错误横幅加「打开记录文件夹」；顺带修 `openRecordsFolder()` 覆写既有 `storageError` 的问题
- 测试 55 → **61 项**；变异检验两个真实世界易犯错误均被抓到（详见 BACKLOG P9 小节）
- UI 层 `test.sh` 编译不到，另跑 `scripts/build.sh` 干净构建，并在产物二进制中确认
  `重新读取`/`重试保存`/新错误文案/私有 `reload()` 符号均存在

**P7 — 换 CI（`abf55df`）**

- 整体替换 `.github/workflows/main.yml`，不是改过滤器
- 单 job 两步：领域测试（先跑，逻辑失败就不花构建分钟数）+ 构建 smoke check
  （采纳 Codex 意见：`test.sh` 只编译 9 个 Swift 文件中的 3 个，UI 层无其他覆盖）
- `branches-ignore: [main]`、`concurrency` 取消被取代的运行、`runs-on: macos-latest`
  避免钉死会被退役的 `macos-15`；零 secret 引用
- 提交前本地预演了三条产物断言命令，并做 YAML 解析校验
- **首次真实运行 success**：46 秒，四行 PASS 末尾 `PASS: 61 total checks`，
  42 行 SwiftCompile/Ld + `BUILD SUCCEEDED`，arm64 + x86_64 通用二进制，
  `grep -x 'com.dilyar.TomatoBarPersonal'` 实际匹配输出
- 46 秒含通用二进制构建快得可疑，**因此拉完整日志逐项核实，没有只看绿色勾**
- 顺带证实 Codex 对 P7 的诊断：同分支同仓库，只把 `branches: '*'` 换成
  `branches-ignore: [main]`，workflow 立刻登记并运行（workflows 0→1、runs 0→1）

**方法论教训（已写入 BACKLOG 记录规则）**

第一次做 `load()` 变异时只改了 decode 一行，结果**无效** —— `load()` 有四个抛错点，
其余仍在抛错，行为未变。**做变异检验必须先确认变异真的改变了可观察行为**，
否则「没抓到」是变异无效而不是测试有洞，会误导出「测试覆盖足够」的错误结论。

---

## 刚做完（2026-09-28，Claude Code 复核 Codex 评审）

对 `d01bc20` 的每条反驳做了**独立验证**，不直接采信。结论：**Codex 全部正确，Claude 原分析有三处事实错误。**

| 我原来的判断 | 实测结果 |
|---|---|
| P4「`lproj` 只出现 3 次 → 并非以独立 build file 形式引用，清理牵连面小」 | ❌ **错**。`project.pbxproj:16` 是 `PBXBuildFile /* Localizable.strings in Resources */`，`:169` 在 Resources build phase，`:217-226` 是 `PBXVariantGroup`，`:33/:36/:37` 是三种语言子引用。我的 `grep -c "lproj"` 只匹配到 path 属性行，**漏掉了全部按 UUID 的间接引用**。只删磁盘文件会破坏构建 |
| P5「每次构造 32 趟**全量**记录扫描，月视图 31 天 → 416 趟」 | ❌ **错两处**。(a) `Analytics.swift:54,59` 的 `Self.totals(records: self.records, …)` 用的是 `:50-53` **筛选并排序后**的 `self.records`（M 条），不是入参全库（N 条）。(b) 九月是 **30** 天不是 31 天。416 是错误假设下的算术，不是实测 |
| P6「保留 `convert.sh` + 一张源图即可」 | ❌ **错**。`Icons/convert.sh:3` `APPICON_SRC=TomatoBar.png`、`:5` `BARICON_SRC=tomato-filled.png` —— **两张源图各服务一个入口**，只留一张会破坏其中一个 |

另外确认 Codex 的三条新发现成立：

- **P1**：我提议的 `NSApp.launchedAsHidden` **在当前 SDK 不存在** —— `xcrun swift -e` 实测报
  `value of type 'NSApplication' has no member 'launchedAsHidden'`。我用问句提出，但若直接实施就是编译错误
- **P7**：我漏了 `.github/workflows/main.yml:53-54` 硬编码 `TomatoBar.app`，而
  `project.pbxproj:372,407` 的 `PRODUCT_NAME = "TomatoBar Personal"` —— **即使 secrets 齐全，Build 步骤也会因产物名不符而失败**
- **P9**：真实 bug，我读过 `retrySave()` 却没发现问题。`Timer.swift:108` 是
  `if !loadFailed { persist() }`，而读盘失败路径（`:37`）恰恰会设 `loadFailed = true` **并且**设 `storageError`；
  `View.swift:50` 与 `MainWindow.swift:221` 又在 `storageError != nil` 时无条件显示该按钮
  → **在读错误场景下按钮 100% 是死的**，用户即使在外部修好了文件也点不动，只能重启

**P8 是最重要的发现**：我提的方案 B 只包住 `App.swift:43` 的 `showMainWindow()`，但
`App.swift:44` 的 `reminder.show()` 同样会在登录时触发，而 `Notifications.swift:22` 里也有
`NSApp.activate(ignoringOtherApps: true)` → **按我原方案实施，登录时仍会抢焦点**。方案 B 不完整。

已确认 Codex 遵守协议：`git show --stat d01bc20` = 仅 `docs/BACKLOG.md` + `docs/HANDOFF.md`，
未碰任何代码；两轮 55 项测试均绿；远程一致。

---

## 刚做完（本次会话，2026-09-28）

1. **完整通读并理解项目**（约 1300 行 Swift + 全部文档）
2. **构建 + 安装 V1.2**：Release 构建通过，签名严格校验通过，v1.1 已备份
3. **移除原版** TomatoBar v3.6.1 → 废纸篓
4. **归档原版容器数据**（脱离 Caches 清理风险 + 脱离 TCC 限制）
5. **补测 `focusDuration()`**：41 → **55 项**。该函数被 6 处引用（含主窗口 46pt 累计总时长），此前**零测试**。`Analytics.swift` 本就在 test.sh 编译列表内，零基建成本
6. **真实数据回归**：把原版 log 里 4 段真实记录（含一段 1.5 秒误触）用原始 epoch 值内联进 `Tests/main.swift`，注明来源与归档路径
7. **变异检验**：注入 3 个错误（`% 60 == 0`→`== 1`、截断→四舍五入、`< 60`→`< 59`），**全部被对应断言抓到**，源码已还原并 diff 确认逐字节一致
8. **`.gitignore` 增加 `docs/**/*.png`**：26 张 16MB QA 截图不进 git，已验证 `tests.txt`、上游 `screenshot.png`、构建必需的 imageset PNG 均未被误伤
9. **首次提交整个个人版 fork**（`8fb1e74`，41 文件，+1684/−782）。此前 HEAD 停在上游 `90a77d6`，**V1.0–V1.2 三个版本的全部源码只存在于工作区**
10. **建私有远程并推送**：`mikilolipop/TomatoBar-Personal`，两个分支，默认分支设为 `feature/personal-focus`；`origin`/`upstream` 分离，消除误推上游风险
11. **修正提交作者**：原被 git 自动填成 `dilyar@dilyardeMacBook-Air.local`（主机名），已 `--amend --reset-author`
12. **建立多 AI 协作结构**：`AGENTS.md`（稳定层）、`CLAUDE.md`（指针）、`docs/HANDOFF.md`（本文件）、`docs/BACKLOG.md`

---

## 刚做完（2026-09-28，Codex 交叉评审）

- 独立核对 P1–P7 的源码、资源、Xcode 引用、传统登录项查询；基线和提交前均跑 55 项测试。
- 只读确认在用应用 activationPolicy=regular；没有关窗、登录切换或宣称端到端焦点验收。
- 核对锁定 LaunchAtLogin 5.0.2 与 SDK/Apple 官方 API，否定 launchedAsHidden 猜测。
- 领域层 `swiftc -O` 月汇总基准：1 / 500 / 5000 条约 0.020 / 1.231 / 5.854 ms（单次，非整页）；
  可复跑脚本写在 BACKLOG，另已执行文档里的脚本验证可用。
- 编码/解码/恢复探针复现 workFinished 仍 needsAttention，形成 P8；静态确认 P9。
- GitHub REST 实查：私有、fork=false、enabled=true，但 workflows/runs/secrets 均 0；
  两个远程分支 workflow blob 相同。事件列表不完整，main 首次未触发原因继续标未证实。
- 修改仅限 BACKLOG / HANDOFF；未改 Swift、测试、CI、设置、历史验收文档或用户数据。
- 不翻案任何原已否决方案；追加两条由评审排除的具体修法，避免接力时误用。

---

## 已否决的方案（**请勿重走**）

| 方案 | 否决理由 |
|---|---|
| 写 `scripts/import-original-log.py` 导入脚本 | 原版 App 已退役，那份 log 冻结在 965 字节 / 10 行，永不增长。为一次性动作留一个需长期维护的脚本是过度工程 —— 直接内联进测试即可 |
| 用 JSON fixture 喂测试 | 违背仓库既有约定（`Tests/main.swift` 全部内联构造 Swift 记录）。会引入文件 IO、解析失败、路径依赖三种新失败模式，换不到好处 |
| 把 V1.0/V1.1/V1.2 拆成三个提交 | 文件是累积修改的，只能靠猜分配 hunk，**那是编造历史**，比一个诚实的快照提交更糟。已在提交信息中说明是 squashed snapshot |
| 只用原版真实数据做测试输入 | 4 段最长 30 分钟，`focusDuration()` 的「小时」两个分支**真实数据永远够不着**。必须补合成值才能全覆盖 |
| 把 16MB QA 截图提交进 git | 永不 diff 的二进制，每次 clone 都要背。已 gitignore，磁盘和 tarball 里有副本 |
| 修改 `design-qa.md` 里的「41 项检查」 | 那是带日期的 V1.2 验收记录，改它等于篡改历史证据。数字过时也保留，V1.3 另写一份 |
| 现在就优化 P5（FocusSummary 重复构造） | 历史否决已由2026-10-11用户修复授权取代：已做刷新隔离、两个汇总缓存及内容失效检查。仍不采信旧静态固定次数估算，不声称已测得页面帧耗时改善 |
| 开启 GitHub Issues 做 backlog | 单人 + 两个 AI，`docs/BACKLOG.md` 随代码走、可 diff、离线可读、不需 API，更简单。仓库建时已设 `has_issues: false` |
| 用休息分钟数相等判断长休息 | Codex 评审：长短时长可以相同，每组数量可中途改变；不能稳定表示本次休息类型 |
| 只把原发布 workflow 的分支过滤从 `*` 改成 `**` | 会让开发分支开始跑缺 secret、带删 prerelease 操作的上游发布流程；应整体设计无 secret 验证流程 |
| 只删 `.lproj` 磁盘文件来清理本地化（P4） | Claude 原判断「无独立 build file 引用」是**错的**：`pbxproj:16/169/217-226/33/36/37` 有完整的 BuildFile + Resources phase + PBXVariantGroup 引用链。只删文件会破坏构建，必须同步处理 variant group / build file / 资源阶段 / knownRegions |
| 用 `grep -c "lproj"` 判断 Xcode 项目引用 | pbxproj 主要靠 **UUID 互引**，按字符串数出现次数会系统性漏掉间接引用。要查引用请用 `PBXBuildFile` / `PBXVariantGroup` / build phase 段落，或直接 `rg 'Localizable|PBXVariantGroup'` |
| 用静态 grep 出现次数推算 SwiftUI 计算属性的动态调用次数（P5） | 静态次数 ≠ 动态次数：分支未必都走、`LazyVStack` 行内访问随记录数增长、闭包内访问是延迟的。SwiftUI 没有自动 memoization 契约，但精确调用数只能靠 Instruments 或临时计数 |
| 用 `NSApp.launchedAsHidden` 判断登录自启 | **该 API 在当前 SDK 不存在**（实测编译错误）。应改用 `NSAppleEventManager.shared().currentAppleEvent` 读 `kAEOpenApplication` 的 `keyAEPropData` 是否为 `keyAELaunchedAsLogInItem`，并在启动事件处理期尽早保存 |
| 只包住 `showMainWindow()` 来实现「登录静默」（方案 B 原始形态） | 不完整。`App.swift:44` 的 `reminder.show()` 同样在登录时触发，`Notifications.swift:22` 也调 `activate(ignoringOtherApps: true)`。见 P8 |
| 删掉 `Icons/` 整个目录 | `convert.sh` 需要 **两张**源图（`TomatoBar.png` → AppIcon，`tomato-filled.png` → 四组菜单栏图标），`README.md` 记录图标来源。源素材与开发工具不因「Xcode 零引用」而失去价值 |
| 用 `strings` 验证 Swift 字面量是否进了产物二进制 | **方法无效**：连 `准备开始`、`正在专注` 这些从未改动的旧字符串也搜不到 —— Swift 把短字符串内联成 small string 存进代码段，不在 cstring 区。改用 `grep -a` 搜 UTF-8 字节 + `nm` 找符号。**用已知存在的旧值校准检测方法**，否则会把「方法失效」误判成「改动没进产物」 |
| 只改一处抛错点来变异检验 `load()` | **无效变异**。`FocusStore.load()` 有四个抛错点（`Data(contentsOf:)`、`JSONDecoder`、`JSONSerialization`、`copyItem`），只把 decode 改成 `try?` 时其余仍在抛错，可观察行为未变。变异检验的前提是变异**真的改变了行为** |
| 只看 CI 的绿色勾就认定步骤做了实事 | 本次 46 秒跑完含通用二进制的 Release 构建，快得可疑。必须拉完整日志核实（PASS 行数、SwiftCompile 行数、断言的实际输出）。步骤「成功」不等于步骤「有效」 |
| 用 System Events 的 `bundle identifier` 或 `unix id` 定位同名进程 | **会静默串到错误进程**，实测 `whose bundle identifier is "…QA13"` 返回正式版 pid，连按 QA13 的 pid 定位后读 `bundle identifier` 也返回正式版的值。做 UI 自动化前必须只剩一个同名进程，且每次交互前读回界面文本核验身份。详见本文件顶部「同名进程陷阱」 |
| 覆盖 `PRODUCT_NAME` 来造 QA 变体 | 与 LaunchAtLogin 的登录辅助 bundle 冲突：`Multiple commands produce …TomatoBar QA13.bundle`。只覆盖 `PRODUCT_BUNDLE_IDENTIFIER` 即可隔离容器，但进程名会相同（见上一条） |
| 把「其他标签」列表显示为全部标签（含主标签） | 移除主标签会让 `tags[1]` 顶上来成为新分类，**静默改变统计归属**，正是规格明确禁止的。主标签只能通过「统计分类」选择器更换 |
| 把「未分类」做成分类选择器里的一个可选项 | 要让记录变成未分类就得清空全部标签，那会摧毁其他标签。它只是空标签列表的显示形态，不是可选值 |

---

## 更新本文件的规则

会话结束时改写这几节：**当前状态**（版本号、HEAD、测试数、数据量）、**进行中**、**下一步**、
**刚做完**（追加，写明日期和执行者）、**已否决的方案**（只增不删）。

「刚做完」按会话追加，过旧的可折叠为一行摘要指向 commit hash。**不要删「已否决的方案」** —— 
那是防止后续 AI 重走弯路的核心资产。
