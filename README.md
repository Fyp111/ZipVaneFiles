# ZipVaneFiles

可复用的本地文件层：浏览、排序、置顶、存储统计，以及重命名、移动、复制、删除和新建文件夹等文件操作。

## 平台

- iOS 17+
- macOS 14+

## 安装

```swift
dependencies: [
    .package(url: "https://github.com/fuyunpeng/ZipVaneFiles.git", from: "0.1.0")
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
