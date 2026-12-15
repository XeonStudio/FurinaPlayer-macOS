# Changelog

## FurinaPlayer macOS v1.01.08.006.1209（第 1 次迭代 · 8 项新增功能 · 6 项修复 · 12-09 编译）

### 新增功能

1. 完成 CoreAudio / AUHAL 音频输出引擎实现，支持共享模式与独占 Hog 模式及设备采样率查询。
2. 构建原生 C++20 声音增益与处理链路，包含 22 种预设音效、Polyphase SRC 升频重采样与 SDM 1-bit 实时试听及 DSF/DoP 导出。
3. 接入 OPRA / AutoEQ 耳机校正目录与 16 段可拖拽自由参数均衡器，支持作者原曲线与听感调整切换以及 EqualizerAPO 文本导入。
4. 新增房间校正（参数模式与 WAV IR 卷积）、虚拟声场（ITD 与反射）及立体声 M/S 声道矩阵模块，并提供 AUv3 宿主插件加载。
5. 实现 SQLite 本地曲库存储及原生二进制 FLAC/ID3v2 元数据与内嵌封面读取。
6. 接入网易云音乐、QQ 音乐、Bilibili 音频扫码及内嵌网页登录，支持同步歌单并导入播放队列。
7. 重构沉浸歌词主题：新增 Apple Music 风格双栏歌词页，基于 Accelerate STFT 与 vDSP 重写 Audition DAW（含 Insight 2 Pro 监测工具）及 PowerPoint 主题宿主桥接。
8. 新增波形音频编辑器、音频转换及 A/B 测听工具与桌面悬浮歌词面板，支持 x86_64 与 arm64 通用二进制打包。

### 问题修复

1. 修复系统 AVURLAsset 无法读取 FLAC Vorbis Comment 与 PICTURE 元数据块导致的艺术家名称缺失和专辑封面空白问题。
2. 修复 OPRA 目录解析时未读取 `data.product_id` 嵌套字段导致的预设数量统计为 0 的问题，并补充厂商图标本地磁盘缓存。
3. 修复参数 EQ 顶部工具栏及 OPRA 统计标签在窄窗口尺寸下的文本截断与按钮折叠问题。
4. 修复 PowerPoint 主题中音频属性徽章因传入拼接字符串引起的 `NaN kHz` 与单位重复显示问题。
5. 使用 CoreImage 高斯模糊处理 Apple Music 歌词页底层封面采样，消除大尺寸缩放后的色块边缘。
6. 修复高分屏截图时 offscreen 窗口约束以及 WKWebView 图层合成问题。
