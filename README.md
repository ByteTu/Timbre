# Timbre · Touch Bar 歌词版

Timbre 是一款用 Swift 开发的 macOS 本地音乐播放器。播放音乐时，Touch Bar 可以只显示当前一句歌词，随演唱进度逐字变色。切换到其他应用后也可以继续显示歌词。

**[下载 v1.0.4 通用安装包](https://github.com/ByteTu/Timbre/releases/download/v1.0.4/Timbre-1.0.4.dmg)** · [发布说明与校验文件](https://github.com/ByteTu/Timbre/releases/tag/v1.0.4) · [歌词版源码](https://github.com/ByteTu/Timbre/tree/v1.0.4)

> 需要 macOS 15.6 或更高版本，支持 Intel 和 Apple 芯片。歌词显示需要配备 Touch Bar 的 MacBook Pro。跨应用显示依赖未公开的 macOS 接口，尚未在实体 Touch Bar 上验证。

<picture>
<source media="(prefers-color-scheme: light)" srcset="https://github.com/user-attachments/assets/ac5ff942-265e-4146-bb49-3e597fb2f9b9">
<source media="(prefers-color-scheme: dark)" srcset="https://github.com/user-attachments/assets/e3e69a7d-b9d4-494e-964f-71c0e0606e14">
<img src="https://github.com/user-attachments/assets/ac5ff942-265e-4146-bb49-3e597fb2f9b9" alt="Timbre 原版播放器主界面">
</picture>

上图为原版播放器。查看新版的主界面和歌词设置，请[下载 v1.0.4 界面截图（6 张 PNG）](https://github.com/ByteTu/Timbre/actions/runs/50265932718/artifacts/17212626775)。截图来自 GitHub Actions 云端 Mac，不含实体 Touch Bar 画面。下载需要登录 GitHub，构建产物有保留期限。

## 安装与使用

1. 打开下载的 `Timbre-1.0.4.dmg`，将 Timbre 拖入「应用程序」。此版本使用临时签名，未经 Apple 公证。更新前建议保留原版备份。
2. 将音乐和同名的 `.lrc` 文件放在同一文件夹，例如 `星夜.flac` 和 `星夜.lrc`。
3. 在 Timbre 的「设置」中添加该音乐文件夹，播放歌曲。
4. 打开「设置」→「Touch Bar · 本地歌词」，确认「启用歌词」已打开。想让歌词在后台继续显示，请打开「切换应用后继续显示（实验性）」。

## 歌词如何跟着音乐变色

Touch Bar 直接读取同名本地 LRC 文件，无需联网搜索歌词。播放器会自动识别以下两种时间标记。

**普通 LRC** 只有每句的开始时间。播放器按相邻两句之间的时长均匀染色，实际演唱节奏可能略有出入。遇到长间奏，可以用空时间行标记上一句的结束时间。

```lrc
[00:01.00]星光落在窗前
[00:05.00]
[00:08.00]风吹过山间
```

**增强型 LRC** 用尖括号标记每个字或词的开始时间。下面这句从第 1 秒开始唱「星」，第 1.6 秒开始唱「夜」，到第 3 秒结束。

```lrc
[00:01.00]<00:01.00>星<00:01.60>夜<00:03.00>
[00:03.00]
```

### 常用设置

| 想要的效果 | 调整方法 |
| --- | --- |
| 只看歌词 | 打开「占满 Touch Bar，隐藏控制栏」。系统可能保留关闭键。 |
| 调整逐字高亮 | 打开「卡拉 OK 逐字高亮」，分别选择已唱、未唱和背景颜色。 |
| 让字更清楚 | 选择字体、字号和粗体，长句可开启横向滚动。 |
| 校正同步 | 歌词出现太晚时调高「歌词提前」，太早时调为负值。每次调整 50 毫秒。 |
| 控制换句和暂停 | 可分别设置换句淡入淡出、暂停时保留歌词、无歌词时恢复系统栏。 |

如果播放时替换了 LRC 文件，或系统收起了歌词，请点「重新加载并显示」。仍然没有歌词时，请检查文件名、所在目录和时间标记。

## 音乐播放与管理

- 支持多个音乐文件夹和多个播放队列，各队列独立保存播放状态。
- 支持 MP3、M4A、AAC、FLAC、WAV、AIF、AIFF、CAF 和 ALAC。
- 采用 macOS 原生界面，支持浅色和深色外观。

## 从源码构建

当前 `main` 分支尚未合入 Touch Bar 功能。要构建与下载版对应的代码，请在安装了 Xcode 26 的 Mac 上检出 `v1.0.4` 标签。

```bash
git clone --branch v1.0.4 --depth 1 https://github.com/ByteTu/Timbre.git
cd Timbre/Timbre
MAC_ARCHS="arm64 x86_64" bash scripts/build-release.sh 1.0.4
```

安装包生成在当前目录的 `dist/Timbre-1.0.4.dmg`。可查看[云端构建与歌词计时测试记录](https://github.com/ByteTu/Timbre/actions/runs/50263208396)。

## 致谢与许可

本项目基于 [akkva/Timbre](https://github.com/akkva/Timbre) 开发。感谢原作者及其上游项目 [Musico](https://github.com/SEANPNEX/Musico) 的贡献。

本项目采用 [MIT 许可证](LICENSE)。
