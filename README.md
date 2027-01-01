# FurinaPlayer macOS

FurinaPlayer macOS 是基于 Swift、AppKit、SwiftUI、Metal、CoreAudio 与 C++20 Accelerate vDSP 编写的 macOS 本地音频播放器。该版本不依赖外部 .NET 运行时，支持 macOS 12.0 Monterey 及以上版本的 Intel (x86_64) 与 Apple Silicon (arm64) 通用二进制运行。

当前版本：`v1.15.01.000.1223`（第 15 次迭代，2026-12-23 编译）

## 下载与安装

前往 GitHub Releases 页面下载 `FurinaPlayer-macOS-v1.15.01.000.1223-Universal.dmg`。打开磁盘映像后，将 `FurinaPlayer.app` 拖入 `Applications` 文件夹即可使用。若系统提示未签名应用拦截，可在「系统设置 - 隐私与安全性」中选择仍要打开。

## 主要功能

音频输出与 DSP 处理管线：
- 基于 CoreAudio / AUHAL 回调的无锁浮点音频管线，支持共享输出与独占（Hog）输出模式。
- 声音增益与处理引擎全部在 C++20 中运行，涵盖 16 段自由参数均衡器（Peak、Low Shelf、High Shelf、Low Pass、High Pass、Notch，支持 Stereo/Left/Right/Mid/Side 作用声道与倾斜斜率 Tilt）、经典 10 段图示推子、OPRA / AutoEQ 耳机补偿（包含 714 个品牌、6238 款型号与 12594 组曲线目录、作者原曲线与听感调整切换、APO 文件导入）、Polyphase SRC 升频重采样、SDM 1-bit 调制与 DSF/DoP 离线导出、22 组声音效果预设、房间脉冲响应（IR）卷积校正、虚拟声场交叉听觉延迟（ITD）、立体声 M/S 声道矩阵以及 AUv3 插件宿主扫描与参数调节。
- Neoverb 混响工作台，支持 Tail 1 / Tail 2 双尾音混合、调制模式、EQ 塑形与混响助手。
- 内置 Mix Assistant 音频频谱分析与 EQ 预设目录，以及纯音测听（Pure-Tone Audiometry）听力测试与听感分析模块。

本地曲库、标签工作台与元数据解析：
- 使用 SQLite 持久化本地曲库索引、播放历史与收藏状态。
- 内置二进制标签解析器，支持直接读取 FLAC STREAMINFO、VORBIS_COMMENT 与 PICTURE 块以及 ID3v2 标签和目录同级封面图片。
- 标签工作台（Tag Workbench），支持批量与单曲元数据字段编辑、歌词编辑与时间轴校对、封面编辑与本地封面匹配、艺术家归档及频谱检查。

沉浸歌词、桌面伴侣与实时音频分析：
- Apple Music 歌词视图：利用 CoreImage 对专辑封面做弥散处理并配合 Metal 背景着色，左侧放置封面与播放控制，右侧同步高亮并滚动歌词，支持点击歌词跳转进度。
- Audition DAW 分析视图：通过 WKWebView 自定义本地协议加载工程，实时推送基于 Accelerate vDSP 计算的 4096 桶双声道波形包络与 768x80 Blackman-Harris STFT 频谱瀑布，底部集成 Insight 2 Pro 监测面板（响度统计、极坐标响度雷达、+4.5 dB/oct 倾斜补偿 64 频段频谱、输入电平表与 Polar Sample / Polar Level / Lissajous 三模式声场相位仪）。
- PowerPoint 演示视图与主题工坊：提供多套可切换样式卡、幻灯片预览队列、字体与背景模糊度调节及底部播放控制栏，内置 Catbot、Spectrum Tide、Terminal Code、Cinema、Mist、Visual Novel 以及多种 PV 歌词排版样式（PV Scatter / PV Scroll / PV Stars）。
- 独立桌面悬浮歌词面板与多套可切换动作的 Furina 桌面宠物面板。

流媒体支持与辅助工具：
- 支持网易云音乐、QQ 音乐与 Bilibili 音频的扫码及内嵌网页登录，本地保存会话凭据后可读取用户创建和收藏的歌单并导入主播放队列。
- 内置波形裁剪编辑器、音频格式转换工具、NCM 解密、A/B 盲听测试与播放音效工具箱（变速、变调、锁定音量、淡入淡出、单声道与定时停止）。

## 环境要求与从源码构建

构建环境需要 macOS 12.0 或更高版本以及 Xcode Command Line Tools（Swift 5.9+）。

运行 DSP 单元测试：

```bash
swift test
```

构建 Universal Release `.app`（x86_64 + arm64）：

```bash
./Scripts/build_app.sh release
```

生成可分发的 `.dmg` 磁盘映像与 `.pkg` 安装包（输出位于 `build/` 目录）：

```bash
./Scripts/package_installer.sh
```

## 项目目录说明

- `Package.swift`：Swift Package 清单，声明 `FurinaCoreDSP`、`FurinaAudioBridge`、`FurinaPlayerApp` 与测试目标。
- `Sources/FurinaCoreDSP/`：C++20 与 Accelerate vDSP 音频处理、滤波器、SRC/SDM 引擎与实时监测分析器。
- `Sources/FurinaAudioBridge/`：Objective-C++ AUHAL 输出桥接与基于 ExtAudioFile 的离线波形包络及 STFT 计算。
- `Sources/FurinaPlayerApp/`：Swift / SwiftUI / AppKit 应用主体、Metal 渲染器、本地主题资源与界面视图。
- `Scripts/`：应用图标生成、应用打包与安装包生成脚本。
- `Tests/FurinaDspTests/`：C++ DSP 模块与监测快照单元测试。
