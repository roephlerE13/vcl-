//
//  CaptureUtils.swift
//  CamGhost
//
//  Tạo CVPixelBuffer đúng format app đang dùng + đóng gói lại thành CMSampleBuffer.
//

import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import CoreImage
import UIKit

public enum CaptureUtils {

    private static let lock = NSRecursiveLock()
    private static var jpegCache: (path: String, data: Data)?

    // MARK: - Format

    public static func isSupported(_ subtype: FourCharCode) -> Bool {
        switch subtype {
        case kCVPixelFormatType_32BGRA,
             kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
             kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange:
            return true
        default:
            return false
        }
    }

    public static func makePixelBuffer(subtype: FourCharCode, size: CGSize) -> CVPixelBuffer? {
        let attrs: CFDictionary = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ] as CFDictionary

        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault,
                                         Int(size.width),
                                         Int(size.height),
                                         subtype,
                                         attrs,
                                         &buffer)
        return status == kCVReturnSuccess ? buffer : nil
    }

    // MARK: - Sample buffer

    /// Nhận buffer gốc của camera, trả về buffer đã thay frame. nil = giữ nguyên frame thật.
    public static func processSampleBuffer(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        let config = ConfigStore.shared.config
        guard config.enabled, config.allowsCurrentBundle() else { return nil }

        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer) else { return nil }
        let subtype = CMFormatDescriptionGetMediaSubType(format)
        guard isSupported(subtype) else { return nil }

        let dims = CMVideoFormatDescriptionGetDimensions(format)
        guard dims.width > 0, dims.height > 0 else { return nil }
        let size = CGSize(width: Int(dims.width), height: Int(dims.height))

        guard let pixelBuffer = makePixelBuffer(subtype: subtype, size: size) else { return nil }
        guard FrameSource.shared.fill(buffer: pixelBuffer,
                                      size: size,
                                      mirror: config.mirror,
                                      config: config) else { return nil }

        var timing = CMSampleTimingInfo()
        guard CMSampleBufferGetSampleTimingInfo(sampleBuffer, at: 0, timingInfoOut: &timing) == noErr else {
            return nil
        }

        var out: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                                                              imageBuffer: pixelBuffer,
                                                              formatDescription: format,
                                                              sampleTiming: &timing,
                                                              sampleBufferOut: &out)
        guard status == noErr else { return nil }
        return out
    }

    // MARK: - Ảnh tĩnh cho photo output / picker

    public static func fakeUIImage() -> UIImage? {
        let config = ConfigStore.shared.config
        guard config.enabled, config.allowsCurrentBundle() else { return nil }
        let c = config.mode == .video
            ? CamGhostConfig.parse(["Mode": "image", "ImageFile": config.imageFile])
            : config
        if let img = FrameSource.shared.currentUIImage(config: c) { return img }
        return FrameSource.shared.currentUIImage(config: config)
    }

    public static func fakeJPEGData(quality: CGFloat = 0.92) -> Data? {
        let config = ConfigStore.shared.config
        guard config.enabled, config.allowsCurrentBundle() else { return nil }
        guard let url = ConfigStore.resolve(config.imageFile) else { return nil }

        lock.lock(); defer { lock.unlock() }
        if let c = jpegCache, c.path == url.path { return c.data }

        guard let img = UIImage(contentsOfFile: url.path),
              let data = img.jpegData(compressionQuality: quality) else { return nil }
        jpegCache = (url.path, data)
        return data
    }

    /// Nếu app chụp ảnh nhưng user chỉ có video -> lấy 1 frame video làm ảnh
    public static func fakeImageForPhotoOrVideo() -> UIImage? {
        let config = ConfigStore.shared.config
        if let img = fakeUIImage() { return img }
        if config.mode == .video, let v = ConfigStore.resolve(config.videoFile) {
            let asset = AVURLAsset(url: v)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = .zero
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil) {
                return UIImage(cgImage: cg)
            }
        }
        return nil
    }
}
