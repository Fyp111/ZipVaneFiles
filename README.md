# ZipVaneFiles

[![CI](https://github.com/Fyp111/ZipVaneFiles/actions/workflows/ci.yml/badge.svg)](https://github.com/Fyp111/ZipVaneFiles/actions/workflows/ci.yml)

可复用的本地文件层：浏览、排序、置顶、存储统计，以及重命名、移动、复制、删除和新建文件夹等文件操作。

## 定位（先看这里）

- **一句话**：ZipVane 的**文件浏览与操作层**——把某个文件夹"当成可管理的空间"，提供列表、搜索和增删改移。
- **它解决什么**：封装 `FileBrowser`，统一处理排序、置顶（相对路径持久化，容器移动后仍有效）、隐藏文件、存储统计和文件操作；列表与深搜都有同步/异步两套接口，避免卡主线程。
- **在体系中的位置**：领域层，依赖 `ZipVaneL10n` 和 `ZipVaneCore` 的 `ZipVaneFoundation` 产品（仅类型嗅探/格式化，不链接 C 引擎）；被 `ZipVaneKit` 使用。
- **什么时候用**：需要浏览、搜索、置顶、重命名、移动、复制、删除文件，或统计文件夹占用时。
- **什么时候不用**：要解压压缩包本身（用 `ZipVaneCore`）、要渲染 SwiftUI 界面（本包只带一个属性面板组件，主界面在 App 里）。
- **体系全图**：见 [ZipVaneKit 的整套体系地图](https://github.com/Fyp111/ZipVaneKit#整套体系地图)。

## 平台

- iOS 17+
- macOS 14+

## 安装

```swift
dependencies: [
    .package(url: "https://github.com/Fyp111/ZipVaneFiles.git", from: "0.1.0")
]
```

## 产品

| Product | 说明 |
| --- | --- |
| `ZipVaneFiles` | 文件浏览与操作能力 |
| `ZipVaneFilesUI` | 与文件层配套的 SwiftUI 组件 |

## 依赖

- `ZipVaneL10n`
- `ZipVaneCore`（使用其中的 `ZipVaneFoundation` 产品）

## 测试

```bash
swift test
```
