<div align="center">

<img src="TomatoBar/Assets.xcassets/AppIcon.appiconset/icon_128x128%402x.png" width="128" height="128"/>

# TomatoBar Personal

macOS 菜单栏番茄钟 · [TomatoBar](https://github.com/ivoronin/TomatoBar) 的个人定制 fork

完全无声 · 事件记录 · 日／周／月复盘 · 原生桌面伴侣

[![tests](https://github.com/mikilolipop/TomatoBar-Personal/actions/workflows/main.yml/badge.svg?branch=main)](https://github.com/mikilolipop/TomatoBar-Personal/actions/workflows/main.yml)
[![download](https://img.shields.io/badge/下载-V1.6.0-orange)](https://github.com/mikilolipop/TomatoBar-Personal/releases/latest)
[![website](https://img.shields.io/badge/官网-mikilolipop.github.io-8a6d3b)](https://mikilolipop.github.io/TomatoBar-Personal/)
![macOS](https://img.shields.io/badge/macOS-12.3%2B-blue)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-orange)
[![license](https://img.shields.io/badge/license-MIT-green)](LICENSE)

### 稳定源码与安装包

`stable/2026-12-10` 封存已验收的稳定源码（应用构建仍报告 **1.6.0 (9)**）。这是源码标签，不是 GitHub Release，也不附带新的安装包。官网的下载入口仍指向原有的 V1.6.0 Release。

本机助手集成默认不开放数据；由使用者选择并授权专用位置。仓库只包含接口源码与合成示例，不应提交真实专注记录、配对配置或凭证。


</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/hero-day-dark.png">
  <img alt="TomatoBar Personal V1.6.0 主窗口（示例数据）" src="screenshot.png">
</picture>

*主窗口日视图 · 支持原生浅／深色切换（截图为示例数据）*

## 这是什么

[TomatoBar](https://github.com/ivoronin/TomatoBar) 是一款优秀的 macOS 菜单栏番茄钟。
这个 fork 在保留其轻量风格的基础上，把它改造成一个**安静、可回溯的专注记录工具**：

- **完全无声** — 移除了全部音频播放代码与素材，休息也从不发出声音
- **事件记录** — 每段专注可以填写名称、多个标签与分类，结束后仍可编辑或删除
- **暂停／继续** — 工作与休息均可暂停，睡眠与退出自动暂停
- **无声置顶提醒** — 时段结束弹出置顶确认窗，不依赖系统通知授权
- **本地持久化** — 历史记录原子写入 `~/Library/Application Support/TomatoBarPersonal/sessions.json`，
  无网络请求、无遥测，数据不出这台 Mac
- **原生主窗口** — 日／周／月三种视图复盘：色块流、堆叠柱、热力日历，像素风动画
- **原生深色模式** — 「暖炭纸感」深色方案，支持跟随系统／浅色／深色三档切换，全场景 WCAG AA 可读性验证
- **桌面伴侣 · 番茄仔 Tomy** — 原生 `@2x` Retina 悬浮桌宠（9 组 72 帧精细微动作：呼吸、敲键盘、捧杯喝茶、庆祝跃起、四向眼神跟随、拖拽钟摆惯性与锁定半透明自动避让穿透）
- **可与原版共存** — 独立 Bundle ID（`com.dilyar.TomatoBarPersonal`）与独立数据目录

界面文案目前为硬编码中文。

## 版本

| 版本 | 内容 |
|---|---|
| V1.6.0（1.6.0） | 「暖炭纸感」原生深色模式（三档外观即时切换、全场景 WCAG AA 对比度验证）、菜单栏悬浮窗二级路由瘦身、大任务完成态与跨组拖拽、6 项数据一致性加固、零空闲轮询节能与冷启动/统计提速。[更新说明](docs/V1.6.0更新说明.md) |
| V1.5.0（3.11.0） | Codex 级 8×9 @2x 桌面伴侣「番茄仔 Tomy」、四向眼神跟随、拖拽钟摆与碰撞逆变换、Auto-Ghost 自动避让、零轮询节能唤醒与提醒窗联动修复。[更新说明](docs/V1.5.0更新说明.md) |
| V1.4.1（3.10.0） | 待办去拥挤重排、Hover Actions、大任务标签继承合并、齿轮图标。[更新说明](docs/V1.4.1更新说明.md) |
| V1.4.0（3.10.0） | Bluebird 风格专注任务流、大任务体系、跳过休息、输入前选标签、Popover 面板折叠。[更新说明](docs/V1.4更新说明.md) |
| V1.3.2（3.9.2） | 修复记录编辑器主分类下拉箭头点击无响应。[更新说明](docs/V1.3.2更新说明.md) |
| V1.3.1（3.9.1） | 待办、分类配色、数值输入及 UI 精修；包含近期存储和计时修复。[更新说明](docs/V1.3.1更新说明.md) |
| V1.3（3.9.0） | 删除单条记录；分类入口常驻、可选图标。[更新说明](docs/V1.3更新说明.md) |
| V1.2（3.8.0） | 原生主窗口，日／周／月复盘，紧凑与大倒计时。[更新说明](docs/V1.2更新说明.md) |
| V1.1（3.7.1） | 记录改名、多标签与标签筛选。[更新说明](docs/V1.1更新说明.md) |
| V1.0（3.7.0） | 事件记录、暂停/继续、完全无声、到时确认提醒。[使用与验证](docs/个人版使用与验证.md) |

## 安装

**下载最新版**：前往 [Releases](https://github.com/mikilolipop/TomatoBar-Personal/releases/latest)，任选一种形式（均支持 Apple Silicon 与 Intel）：

| 文件 | 用法 |
|---|---|
| `TomatoBarPersonal-<版本>.dmg` | 打开后把番茄图标拖进 Applications |
| `TomatoBarPersonal-<版本>.zip` | 解压后把 app 移入 Applications |
| Source code (tar.gz/zip) | GitHub 自动附带，从源码构建 |

GitHub 下载包使用 ad-hoc 签名，未做付费公证。首次打开若被 Gatekeeper 拦截：

```sh
xattr -dr com.apple.quarantine "/Applications/TomatoBar Personal.app"
```

也可以直接从源码构建（需要 Xcode 与 Command Line Tools）：

```sh
git clone https://github.com/mikilolipop/TomatoBar-Personal.git
cd TomatoBar-Personal
./scripts/build.sh                 # Release 构建 + 严格签名校验
open "/tmp/TomatoBar-personal-build/Build/Products/Release/TomatoBar Personal.app"
```

本机源码构建使用项目的 Automatic Personal Team 开发签名，默认同时构建 Apple Silicon 与 Intel。
公开下载包从同一产物制作副本并重签为 ad-hoc，不携带本机开发签名。
若从其他位置拷贝后被 Gatekeeper 拦截：

```sh
xattr -dr com.apple.quarantine "/Applications/TomatoBar Personal.app"
```

## 开发

```sh
sh scripts/test.sh                      # 领域检查，不需要签名
sh scripts/build.sh                     # 构建应用和 SwiftPM 依赖
sh scripts/test-bridge.sh               # 构建后运行，复用同一 TOMATOBAR_BUILD_DIR
sh scripts/test-launch-context.sh        # 合成启动事件
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest -v Tests.MCPReview.test_bridge_server
```

- 领域层（状态机、存储、统计）与 UI 分离，`test.sh` 只编译领域层，秒级完成
- 默认分支为 **`main`**（个人版主线）；`upstream/main` 保留用于追踪和对比上游基线
- 提交前 `scripts/test.sh` 必须全绿
- 开发分支里的助手提案和 ChatGPT 本机计时是独立功能；本地测试通过不代表已合入主线或随安装包发布。见 [助手提案桥接](docs/助手提案桥接.md) 和 [ChatGPT 本机专注](docs/ChatGPT本机专注.md)。
- 更多约定见 [`AGENTS.md`](AGENTS.md) 与 [`docs/GIT_WORKFLOW.md`](docs/GIT_WORKFLOW.md)，演进记录见 [`docs/HANDOFF.md`](docs/HANDOFF.md) 与 [`docs/BACKLOG.md`](docs/BACKLOG.md)

## 与外部工具的集成

可以用 URL scheme 从命令行或自动化工具启停计时：

```sh
open tomatobar-personal://startStop
```

## 鸣谢

感谢第一批客户 **nafi**、**Chiwawa** 和 **ElF**。

谢谢你们在 TomatoBar Personal 起步时给予的信任与支持。

## 许可与致谢

- 基于 [Ilya Voronin 的 TomatoBar](https://github.com/ivoronin/TomatoBar)（[MIT License](LICENSE)），
  个人版改动同样以 MIT 发布；上游的全部提交者贡献保留在 Git 历史中
- 像素插画与动画为本 fork 制作的资源（上游项目中不存在）
- 感谢 [ivoronin](https://github.com/ivoronin) 创造了干净的起点
