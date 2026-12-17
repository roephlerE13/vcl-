//
//  FrameSource.swift
//  CamGhost
//
//  Nguồn frame giả: video (lặp vô hạn) hoặc ảnh tĩnh.
//  Trả về CIImage, render thẳng vào CVPixelBuffer của app -> 0 copy qua CPU.
//

import Foundation
import AVFoundation
import CoreImage
import CoreVideo
import UIKit

public final class FrameSource {

    public static let shared = FrameSource()

    private let lock = NSRecursiveLock()
    private let ciContext = CIContext(options: [CIContextOption.cacheIntermediates: false])

    private var reader: AVAssetReader?
    private var readerOutput: AVAssetReaderTrackOutput?
    private var loadedVideoPath: String?

    private var staticImage: CIImage?
    private var loadedImagePath: String?
    private var lastStartAttempt: Date = .distantPast

    private init() {}

    // MARK: - Public

    /// Render 1 frame giả vào buffer. Trả về false = không có nguồn -> app dùng camera thật.
    @discardableResult
    public func fill(buffer: CVPixelBuffer, size: CGSize, mirror: Bool, config: CamGhostConfig) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        lock.lock(); defer { lock.unlock() }

        guard var image = nextImageLocked(config: config) else { return false }

        image = FrameSource.aspectFill(image, into: size)
        if mirror {
            let flip = image.transformed(by: CGAffineTransform(translationX: size.width, y: 0)
                .scaledBy(x: -1, y: 1))
            image = flip.cropped(to: CGRect(origin: .zero, size: size))
        }
        ciContext.render(image,
                         to: buffer,
                         bounds: CGRect(origin: .zero, size: size),
                         colorSpace: CGColorSpaceCreateDeviceRGB())
        return true
    }

    /// Ảnh UIImage (cho photo output / image picker)
    public func currentUIImage(config: CamGhostConfig) -> UIImage? {
        lock.lock(); defer { lock.unlock() }
        guard let img = nextImageLocked(config: config) else { return nil }
        guard let cg = ciContext.createCGImage(img, from: img.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    // MARK: - Nguồn

    private func nextImageLocked(config: CamGhostConfig) -> CIImage? {
        switch config.mode {
        case .image:
            return loadStaticImage(config: config)
        case .video:
            if let img = nextVideoImage(config: config) { return img }
            // video lỗi -> fallback ảnh nếu có
            return loadStaticImage(config: config)
        }
    }

    private func loadStaticImage(config: CamGhostConfig) -> CIImage? {
        guard let url = ConfigStore.resolve(config.imageFile) else { return nil }
        if loadedImagePath == url.path, let img = staticImage { return img }
        guard let img = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
        loadedImagePath = url.path
        staticImage = img
        return img
    }

    private func nextVideoImage(config: CamGhostConfig) -> CIImage? {
        guard let url = ConfigStore.resolve(config.videoFile) else { return nil }

        if loadedVideoPath != url.path {
            loadedVideoPath = url.path
            startReader(url: url)
        } else if reader?.status != .reading {
            startReader(url: url)
        }
        guard let out = readerOutput else { return nil }

        if let sbuf = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sbuf) {
            return CIImage(cvPixelBuffer: pb)
        }
        // hết video -> quay vòng ngay từ frame đầu
        startReader(url: url)
        if let sbuf = readerOutput?.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sbuf) {
            return CIImage(cvPixelBuffer: pb)
        }
        return nil
    }

    private func startReader(url: URL) {
        // video hỏng/không đọc được -> chỉ thử lại 1 lần/giây, không spam 30fps
        let now = Date()
        guard now.timeIntervalSince(lastStartAttempt) > 1.0 else { return }
        lastStartAttempt = now

        reader?.cancelReading()
        reader = nil
        readerOutput = nil

        guard let track = AVURLAsset(url: url).tracks(withMediaType: .video).first else { return }
        guard let r = try? AVAssetReader(asset: AVURLAsset(url: url)) else { return }
        let settings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        out.alwaysCopiesSampleData = false
        guard r.canAdd(out) else { return }
        r.add(out)
        guard r.startReading() else { return }

        reader = r
        readerOutput = out
    }

    // MARK: - Helper

    /// Scale + crop giữa (aspect fill)
    private static func aspectFill(_ image: CIImage, into size: CGSize) -> CIImage {
        let e = image.extent
        guard e.width > 0, e.height > 0 else { return image }
        let scale = max(size.width / e.width, size.height / e.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let se = scaled.extent
        let dx = (size.width - se.width) / 2 - se.origin.x
        let dy = (size.height - se.height) / 2 - se.origin.y
        return scaled
            .transformed(by: CGAffineTransform(translationX: dx, y: dy))
            .cropped(to: CGRect(origin: .zero, size: size))
    }
}
