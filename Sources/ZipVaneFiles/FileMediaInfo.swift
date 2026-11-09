import Foundation
import ImageIO
import AVFoundation

/// 读图与读媒体元数据的系统封装，只服务「属性」面板这一类低频查询。
/// ImageIO 管像素尺寸，AVFoundation 管音视频时长——都是系统框架，
/// ZipVaneFiles 依旧零第三方依赖。
extension FileOperations {

    /// Image file pixel dimensions. Returns `nil` for damaged files,
    /// non-images and anything ImageIO cannot open.
    public static func pixelDimensions(of url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return nil
        }
        guard let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (width, height)
    }

    /// Duration in seconds of an audio/video file. `nil` when the asset
    /// cannot be loaded or reports a non-positive duration.
    public static func mediaDuration(of url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }
}
