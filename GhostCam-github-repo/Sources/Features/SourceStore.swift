//
//  SourceStore.swift
//  GhostCam
//
//  Quản lý thư mục nguồn giả nằm trong container của app:
//      <App>/Documents/CamGhost/source.mov      (video lặp)
//      <App>/Documents/CamGhost/source.jpg      (ảnh tĩnh)
//      <App>/Documents/CamGhost/config.plist    (cấu hình CamGhost đọc lúc chạy)
//
//  CamGhost.dylib đọc đúng thư mục này (xem ConfigStore trong CamGhostConfig.swift),
//  nên app này vừa là công cụ nạp nguồn, vừa là chỗ test hook.
//

import Foundation
import UIKit
import Darwin
import UniformTypeIdentifiers

final class SourceStore: ObservableObject {

    static let shared = SourceStore()

    @Published var videoExists: Bool = false
    @Published var imageExists: Bool = false
    @Published var dylibLoaded: Bool = false
    @Published var mode: String = "video"
    @Published var lastMessage: String = ""

    let dir: URL
    let configURL: URL

    private init() {
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = doc.appendingPathComponent("CamGhost", isDirectory: true)
        configURL = dir.appendingPathComponent("config.plist")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        writeDefaultConfigIfNeeded()
        reload()
    }

    // MARK: - Trạng thái

    /// Kiểm tra dylib đã được nạp vào process chưa (ký hiệu C do CamGhost xuất ra)
    static func isDylibLoaded() -> Bool {
        guard let handle = dlopen(nil, RTLD_NOW) else { return false }
        return dlsym(handle, "CamGhostStart") != nil
    }

    func reload() {
        let fm = FileManager.default
        videoExists = fm.fileExists(atPath: videoURL.path)
        imageExists = fm.fileExists(atPath: imageURL.path)
        if let dict = NSDictionary(contentsOf: configURL) as? [String: Any],
           let m = dict["Mode"] as? String {
            mode = m
        }
        dylibLoaded = SourceStore.isDylibLoaded()
    }

    var videoURL: URL { dir.appendingPathComponent("source.mov") }
    var imageURL: URL { dir.appendingPathComponent("source.jpg") }

    // MARK: - Config

    private func writeDefaultConfigIfNeeded() {
        guard !FileManager.default.fileExists(atPath: configURL.path) else { return }
        let dict: [String: Any] = [
            "Enabled": true,
            "Mode": "video",
            "VideoFile": "source.mov",
            "ImageFile": "source.jpg",
            "Mirror": true,
            "ApplyToVideoOutput": true,
            "ApplyToPhotoOutput": true,
            "ApplyToImagePicker": true,
            "BypassBiometrics": false,
            "BundleAllowList": [String]()
        ]
        write(dict)
    }

    private func write(_ dict: [String: Any]) {
        if let data = try? PropertyListSerialization.data(fromPropertyList: dict,
                                                          format: .xml,
                                                          options: 0) {
            try? data.write(to: configURL)
        }
    }

    func setMode(_ value: String) {
        var dict = (NSDictionary(contentsOf: configURL) as? [String: Any]) ?? [:]
        dict["Mode"] = value
        write(dict)
        mode = value
        lastMessage = "Mode = \(value)"
    }

    // MARK: - Nạp nguồn

    func saveVideo(from provider: NSItemProvider, done: @escaping (Bool) -> Void) {
        let typeID = UTType.movie.identifier
        guard provider.hasItemConformingToTypeIdentifier(typeID) else {
            lastMessage = "File này không phải video"
            done(false)
            return
        }
        let dest = videoURL
        provider.loadFileRepresentation(forTypeIdentifier: typeID) { url, _ in
            guard let url = url else {
                DispatchQueue.main.async { done(false) }
                return
            }
            let fm = FileManager.default
            try? fm.removeItem(at: dest)
            var ok = (try? fm.copyItem(at: url, to: dest)) != nil
            if !ok, let data = try? Data(contentsOf: url) {
                ok = (try? data.write(to: dest)) != nil
            }
            DispatchQueue.main.async {
                self.reload()
                self.lastMessage = ok ? "Đã lưu video → source.mov" : "Lưu video thất bại"
                done(ok)
            }
        }
    }

    func saveImage(from provider: NSItemProvider, done: @escaping (Bool) -> Void) {
        let typeID = UTType.image.identifier
        guard provider.hasItemConformingToTypeIdentifier(typeID) else {
            lastMessage = "File này không phải ảnh"
            done(false)
            return
        }
        let dest = imageURL
        provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, _ in
            guard let data = data,
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.95) else {
                DispatchQueue.main.async { done(false) }
                return
            }
            let ok = (try? jpeg.write(to: dest)) != nil
            DispatchQueue.main.async {
                self.reload()
                self.lastMessage = ok ? "Đã lưu ảnh → source.jpg" : "Lưu ảnh thất bại"
                done(ok)
            }
        }
    }

    func clearVideo() {
        try? FileManager.default.removeItem(at: videoURL)
        reload()
        lastMessage = "Đã xoá source.mov"
    }

    func clearImage() {
        try? FileManager.default.removeItem(at: imageURL)
        reload()
        lastMessage = "Đã xoá source.jpg"
    }
}
