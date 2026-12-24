# 市井 for Mac

把网页版「少年先生的每日新闻」搬进一个原生 macOS 应用：左侧栏目、中间列表、右侧全文，
站内 HTML 正文用原生控件排版（不套 WebView），段末红箭头可跳原文。

顺带把「中国队赛程」的赛程数据收进来，体育栏目与新闻栏目共用同一套卡片版式。

![截图](截图.png)

## 功能

- **新闻栏目**：今日要闻、苹果和特斯拉、苏里亚克和渔夫、海峡两岸、刘慈欣、流媒体上新、Mac 开源、iOS 限免，另支持自建 RSS 源。
- **搜索**：标题 + 正文全文检索，命中后自动打开首条。
- **阅读**：中间列表点开右侧全文，保留正文里的行内链接（可点），段末「原文」箭头跳浏览器。
- **体育**（内置赛程数据）：
  - 最新消息：按乒乓球 / U 系列 / 海外球员等分类，卡片为「分类徽章 · 日期 · 来源 + 加粗短标题 + 摘要 + 右侧缩略图」。
  - 中国足球队 / 中国篮球队 / U 系列国家队：赛程卡片，按进行中、即将开始、已结束分组。
  - 中国乒乓球队：WTT / 三大赛 / 世青赛·亚洲赛事分组，组内按进行中、即将开始、已完成排列，点击看赛事详情。
  - 世界排名：FIFA、FIBA 中国队排名 + ITTF 五个分项排名。
  - 赛程日历：按月浏览全部赛程。
- **外观**：浅色 / 深色两套 App 图标，随系统外观切换（Icon Composer 文档 + actool 编译）。

## 目录结构

```
每日新闻Mac/
├── Sources/
│   ├── App.swift               # @main、窗口、菜单、首次窗口尺寸
│   ├── Models.swift            # 栏目定义、News 模型、日期解析
│   ├── Store.swift             # 本地库读写、合并去重、同步源、收件箱、已读
│   ├── CloudSync.swift         # iCloud 云盘同步（新闻库 + 已读状态双向合并）
│   ├── Blocks.swift            # 站内 HTML → 原生段落块（h2/h3/p/li）
│   ├── Views.swift             # 三栏界面、详情、侧边栏、体育宿主切换
│   ├── RSS.swift               # RSS 抓取与解析
│   ├── SportModels.swift       # 赛程、排名、比分数据模型
│   ├── SportEmbed.swift        # 体育面板宿主（滚动区 + 按栏目切换）
│   ├── SportPanels.swift       # 新闻 / 赛程 / 乒乓球 / 排名 / 日历面板
│   ├── SportCards.swift        # 新闻卡、赛程卡、赛事卡、排名卡
│   ├── SportComponents.swift   # 卡片基类与通用控件
│   ├── SportText.swift         # 标题 / 摘要拆分与截断
│   ├── SportUIHelper.swift     # 标签、徽章、日期等 UI 工厂
│   ├── SportCalendarPanel.swift
│   └── SportDetailSheet.swift  # 赛事详情弹层
├── Resources/
│   ├── seed.json               # 首次启动写入的全量新闻
│   └── data/data.json          # 内置赛程 / 排名 / 比分数据
├── AppIcon.icon                # Icon Composer 文档（浅色、深色两层）
├── Info.plist
├── build.sh                    # swiftc + actool + 组装 .app + 临时签名
├── make_seed.py                # 重新生成 seed.json
└── 使用说明.txt
```

## 构建

```bash
./build.sh
cp -R build/市井.app /Applications/
```

要求 Xcode 命令行工具（Swift 6）与 `actool`（Xcode 自带），部署目标 macOS 15，架构 arm64。

## 数据

- 本地库：`~/Library/Application Support/市井/news.json`，已读状态 `read.json`，收件箱 `inbox/`（旧版「每日新闻」目录会自动迁移）。
- 去重键：`category | title | publishDate`。
- 新闻可全量从网页版接口抓取；体育数据来自内置 `Resources/data/data.json`，随版本更新。
- **iCloud 同步**：新闻库与已读状态镜像到 iCloud 云盘 `市井/` 文件夹（`news.json`、`read.json`），登录同一 Apple ID 的其他 Mac 打开应用即自动合并。合并规则：新闻按去重键取并集（同键取内容更完整的一版，不会互相覆盖丢失）；已读状态按每条最后一次「标已读 / 标未读」的时间取新，两种操作都能双向传播。侧边栏底部显示同步状态，点一下立即同步；可在「同步源」设置里关闭。
- 所有条目均标注来源媒体与日期，未核实的内容标注「待定 / 未收录」。

## 版本

- **1.32**：新增 iCloud 同步（新闻库 + 已读状态双向合并，已读状态改为带时间戳的按键记录）；侧边栏底部显示同步状态并可点按立即同步，菜单新增「立即同步 iCloud」⌘⇧R 与开关。
- **1.31**：体育各栏目按新闻模板重排（徽章 · 日期 · 来源 / 加粗短标题 / 摘要 / 右侧缩略图）；列表铺满栏宽，状态列贴右，ITTF 排名行对齐；去掉体育栏目右侧「未选择内容」占位。
- **1.30**：体育改为两栏内嵌面板，栏目内独立滚动。
- **1.22**：首个完整版（新闻三栏 + 体育赛程）。
