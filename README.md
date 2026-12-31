# DuoLife (双生生活)

## 使用 Homebrew 安装

支持 Apple Silicon 和 macOS 14 及以上版本。

```bash
brew tap xcaiii/tap
brew install --cask xcaiii/tap/duolife
```

如果 Homebrew 提示需要信任，请先查看 [Cask 文件](https://github.com/xcaiii/homebrew-tap/blob/main/Casks/duolife.rb)，确认后执行 `brew trust --cask xcaiii/tap/duolife`，再重试安装。

安装包使用临时签名，未经 Apple 公证。首次打开可能被系统拦截，请先核对来源和校验值。

## 更新已安装的版本

通过 Homebrew 安装后，退出 DuoLife，再执行以下命令。

```bash
brew update
brew upgrade --cask xcaiii/tap/duolife
```

Homebrew 安装的是 Tap 指定的 [正式发布版本](https://github.com/xcaiii/DuoLife/releases/latest)。仅推送源码不会触发更新。

**DuoLife** 是一款专为 macOS 设计的原生轻量级「工作 (Work) / 生活 (Life)」双模式日程与任务管理应用。深度集成系统级 EventKit（日历与提醒事项），提供丝滑的月历大沙盘、单日日程规划与未排期待办池。

## 数据与隐私

- 日历和提醒事项通过 EventKit 访问，同步取决于系统账户设置。
- 启用 Linear 后会访问 Linear API。密钥保存在钥匙串，任务快照以明文 JSON 缓存在 `~/Library/Caches/com.xcai.DuoLife/linear_snapshot.json`。在应用内清除密钥会尝试删除缓存。
- 使用 AI 加工时，输入内容及团队、工作流、项目等上下文会发送到配置的 Magpie 网关。默认网关在本机，模型提供方仍可能在云端。请确认有权分享这些内容。

---

## 🌟 核心特性

### 1. 双模式无缝切换 (Work & Life)
* **独立可见性预设**：工作模式与生活模式各自拥有独立的日历与提醒事项清单显示/隐藏过滤配置。
* **独立默认目标**：创建新日程或待办时，自动归入对应模式指定的默认日历或清单。

### 2. Apple 原生级月历大沙盘
* **跨天连续通栏横幅 (Spanning Banner)**：节假日连休与多天日程自动合并为贯通多天的连续彩色长横幅，跨周自动平滑断接，告别碎格重复。
* **智能零碰撞多轨道排版引擎 (Multi-Track Layout Engine)**：周行级别自动计算轨道高度，跨天日程、单天全天日程、定时日程与待办事项整齐排布。
* **原生待办事项圆圈形态**：月历中的待办事项采用 macOS 原生空心圆（未完成）与实心圆（已完成）勾选样式，直观区分日程与待办。
* **农历与公历融合**：单元格清晰呈现农历节气、初几以及突出高亮的今日标识。

### 3. 三栏与双向自由分栏交互
* **左右自由调节**：左侧任务侧边栏与右侧主画布支持平滑拖拽，支持双击恢复 320pt 经典宽度，并支持 `⌘B` 一键折叠/展开。
* **上下高度调节**：左侧上半部分「单日日程规划」与下半部分「待办池」支持拖拽分配比例。
* **满帧性能架构**：拖拽过程与磁盘持久化（`UserDefaults`）分离，内存状态即时响应，120 FPS 丝滑无卡顿。

### 4. 极致原生的深色与浅色模式沉浸感
* 窗口全尺寸贯穿（`fullSizeContentView`），顶栏与侧边栏背景延伸至窗口边缘，彻底消除安全区暗色色块。
* 左右顶栏高度（56pt）与基线严密对齐，下划微米分割线横贯整个窗口，空间通透舒适。

### 5. 跨宇宙智能输入与穿透搜索
* 自然语言解析（NLP）：支持智能提取时间、日期、优先级与标题。
* 全局穿透搜索（⌘F）：支持对系统全量日历与提醒事项进行实时毫秒级搜索。

---

## 🛠 技术架构与构建

* **语言与框架**：Swift 6、SwiftUI、Observation、AppKit、EventKit
* **项目结构**：
  * `Sources/DuoLife`：应用入口与 App Delegate 配置
  * `Sources/DuoLifeCore`：核心业务逻辑、服务层（`CalendarDataManager`、`NaturalLanguageParser`、`DateUtils`）与视图组件
  * `Tests/TestRunner`：自动化单元测试套件
  * `scripts/package.sh`：自动化编译、打包为 `.app` 及本地代码签名脚本

### 编译与测试指令

```bash
# 运行自动化测试套件
swift build --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
.build/debug/TestRunner

# 打包发布版并签名
./scripts/package.sh release

# 从已提交的 HEAD 生成配套的 ZIP 和 Cask，输出到 build/release.*
./scripts/release.sh
```

### 维护者发布流程

在公开仓库的 `main` 分支更新 `Resources/Info.plist` 中的 `CFBundleShortVersionString`（三段数字）并递增 `CFBundleVersion`。提交并推送通过测试的代码后，在该提交上执行以下命令。

```bash
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
git tag "v$version" && git push origin "refs/tags/v$version"
```

[发布工作流](https://github.com/xcaiii/DuoLife/actions/workflows/release.yml) 会运行测试、构建 Apple Silicon 安装包、创建 GitHub Release，下载核验后自动更新 Homebrew Tap 的版本与 SHA-256。普通分支推送不会发布。手动运行仅测试构建和 Tap 访问，不会写入 Release 或 Tap。

若发布成功但 Tap 更新失败，修复原因后重新运行原标签的工作流。它会复用已发布的 ZIP。请勿移动已发布的标签。

---

## 📝 最近更新日志

* **feat(sync)**: 为日历日程与提醒事项接入重复规则（预设/自定义星期/结束条件、重复日程分段编辑删除）及位置/地理围栏（MapKit 地点联想与到达/离开围栏）EventKit 双向同步。
* **feat(calendar)**: 仿 Apple Calendar 重构无滚动条虚拟无限周流画布，支持触控板原生 120Hz 惯性、鼠标滚轮平滑阻尼、阶梯跨月边界与 O(1) 按周布局缓存。
* **feat(board)**: 新增主画布「月历 (`⌘1`) / 待办看板 (`⌘2`)」一键切换，支持「按进度」与「按清单」双维度看板、跨列拖拽排期/完工/换清单、列内 NLP 快速新建与高优筛选。
* **feat(calendar)**: 实现 macOS 原生风格的跨天通栏日程横幅与周行多轨道排版引擎。
* **feat(reminder)**: 月历视图中的待办事项升级为原生空心/实心圆圈勾选样式。
* **fix(sheet)**: 修复月历双击未来日期新建事项保存后日期定位回到今天的问题，新增自动聚焦联动。
* **perf(layout)**: 重构左右与上下分栏拖拽手势，状态内存化隔离，彻底解决高频拖拽卡顿与残影问题。
* **style(ui)**: 深度优化深色模式下的窗口顶栏与侧边栏渲染，修复 Safe Area 遮挡断层，统一左右顶栏高度（56pt）与基线排版。
