# SoundWave

iOS 音乐 App：fnos NAS 曲库 → 华为 Sound（DLNA）拉流播放。纯控制点，不碰音频流。

## 功能
- 封面墙 / 艺术家 / 歌曲 三视图，点击专辑整张推送到音箱
- 播放控制：播放/暂停/切歌/进度拖动/音量（RenderingControl）
- 搜索：歌曲/专辑/艺术家
- 锁屏 Now Playing（系统标准卡片）
- 主题设置：外观模式 / 强调色 / 背景取封面色强度

## 架构
```
SoundWave/
  App/        入口、主题、配置
  Core/
    UPnP/     SOAP 客户端 + XML 工具
    Library/  ContentDirectory Browse + DIDL-Lite 解析
    Player/   MediaRenderer (AVTransport/RenderingControl) + PlayerController (队列编排)
    NowPlaying/ 锁屏集成
  UI/        SwiftUI 界面
```

## 构建
本地（需 macOS + xcodegen）：
```
xcodegen generate
open SoundWave.xcodeproj
```

CI：push 到 main 自动构建未签名 ipa（Actions → build-ipa → Artifacts），
下载后用全能签/AltStore 侧载。

## 设备约定
- 音箱: 192.168.50.209:49494（华为 Sound 立体声组合，DLNA 已开启）
- NAS: fnos 192.168.50.20，DLNA 服务地址在 App 设置中填入
- 音箱不响应 SSDP 组播发现 → App 直接用配置地址连接
- DLNA 与蓝牙互斥（固件限制）
