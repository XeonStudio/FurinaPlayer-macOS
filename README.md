# FurinaPlayer-macOS
基于 Swift、AppKit、SwiftUI、Metal、CoreAudio 与 C++20 Accelerate vDSP 开发，适用于 macOS 12.0 Monterey 及以上版本的 Intel 与 Apple Silicon 设备。
安装方式：
下载附件 `FurinaPlayer-macOS-v1.01.08.006.1209-Universal.dmg` 或 `FurinaPlayer-macOS-v1.01.08.006.1209-Universal.pkg`。打开 DMG 后将 `FurinaPlayer.app` 拖入 `Applications` 文件夹即可使用。若系统提示未签名应用拦截，可在「系统设置 - 隐私与安全性」中选择仍要打开。

本版本包含的核心功能：
- CoreAudio 共享 / 独占模式音频输出与无锁实时 DSP 处理链路
- 声音增益与处理：16 段自由参数 EQ、OPRA / AutoEQ 耳机校正、房间 IR 卷积、Polyphase SRC 升频、SDM 1-bit 调制与 DSF/DoP 导出、22 组音效预设、虚拟声场、立体声 M/S 矩阵与 AUv3 插件支持
- 原生 FLAC/ID3v2 二进制标签及嵌入式封面读取与 SQLite 曲库索引
- 在线流媒体扫码登录、凭据本地保存与歌单导入队列播放
- 沉浸歌词三大主题：Apple Music 双栏歌词、Audition DAW（含 4096 桶波形、768x80 STFT 频谱瀑布与 Insight 2 Pro 监测分析仪）以及 PowerPoint 演示主题
- 内置音频裁剪编辑器、格式转换器、A/B 测听与桌面歌词浮窗
