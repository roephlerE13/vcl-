//
//  CamGhostConfig.swift
//  CamGhost
//
//  Đọc cấu hình từ plist, tự nạp lại khi file thay đổi (không cần respring).
//  Thứ tự tìm file cấu hình:
//    1) /var/mobile/Media/CamGhost/config.plist      (máy jailbreak)
//    2) <App>/Documents/CamGhost/config.plist        (máy thường - inject dylib)
//    3) <App>/Library/Application Support/CamGhost/config.plist
//

import Foundation

public struct CamGhostConfig {

    public enum SourceMode: String {
        case video   // phát video lặp lại (dùng cho liveness / call)
        case image   // ảnh tĩnh
    }

    public var enabled: Bool = true
    public var mode: SourceMode = .video

    /// Tên file hoặc đường dẫn tuyệt đối
    public var videoFile: String = "source.mov"
    public var imageFile: String = "source.jpg"

    /// Lật ngang (camera trước thường bị ngược)
    public var mirror: Bool = true

    /// Bơm frame vào AVCaptureVideoDataOutput (call video, WebRTC, Zalo/WA/TG/Messenger)
    public var applyToVideoOutput: Bool = true

    /// Thay ảnh trả về từ AVCapturePhotoOutput (chụp ảnh eKYC)
    public var applyToPhotoOutput: Bool = true

    /// Thay ảnh trả về từ UIImagePickerController (nhiều app eKYC dùng cái này)
    public var applyToImagePicker: Bool = true

    /// Cho LAContext.evaluatePolicy luôn trả về true (bỏ qua FaceID/TouchID bước xác thực)
    public var bypassBiometrics: Bool = false

    /// Rỗng = áp dụng cho mọi app. Có bundle id = chỉ áp dụng cho các app đó.
    public var bundleAllowList: [String] = []

    public init() {}

    // MARK: - Parse

    public static func parse(_ dict: [String: Any]) -> CamGhostConfig {
        var c = CamGhostConfig()
        if let v = dict["Enabled"] as? Bool { c.enabled = v }
        if let v = dict["Mode"] as? String, let m = SourceMode(rawValue: v.lowercased()) { c.mode = m }
        if let v = dict["VideoFile"] as? String { c.videoFile = v }
        if let v = dict["ImageFile"] as? String { c.imageFile = v }
        if let v = dict["Mirror"] as? Bool { c.mirror = v }
        if let v = dict["ApplyToVideoOutput"] as? Bool { c.applyToVideoOutput = v }
        if let v = dict["ApplyToPhotoOutput"] as? Bool { c.applyToPhotoOutput = v }
        if let v = dict["ApplyToImagePicker"] as? Bool { c.applyToImagePicker = v }
        if let v = dict["BypassBiometrics"] as? Bool { c.bypassBiometrics = v }
        if let v = dict["BundleAllowList"] as? [String] { c.bundleAllowList = v }
        return c
    }

    /// Config này có được phép chạy trong app hiện tại không
    public func allowsCurrentBundle() -> Bool {
        guard !bundleAllowList.isEmpty else { return true }
        let bid = Bundle.main.bundleIdentifier ?? ""
        return bundleAllowList.contains(bid)
    }
}

// MARK: - Store

public final class ConfigStore {

    public static let shared = ConfigStore()

    private let lock = NSRecursiveLock()
    private var cached: CamGhostConfig?
    private var cachedStamp: String?
    private var lastCheck: Date = .distantPast
    private var watcher: DispatchSourceTimer?

    public var config: CamGhostConfig {
        lock.lock(); defer { lock.unlock() }
        refreshIfNeededLocked()
        return cached ?? CamGhostConfig()
    }

    public func invalidate() {
        lock.lock(); defer { lock.unlock() }
        cachedStamp = nil
        lastCheck = .distantPast
        refreshIfNeededLocked()
    }

    /// Kiểm tra lại file cấu hình tối đa 1 lần / 1.5 giây (gọi từ callback 30fps)
    private func refreshIfNeededLocked() {
        let now = Date()
        if cached != nil, now.timeIntervalSince(lastCheck) < 1.5 { return }
        lastCheck = now

        guard let url = ConfigStore.configURL() else {
            if cached == nil { cached = CamGhostConfig() }
            return
        }
        let stamp = ConfigStore.stamp(for: url)
        if stamp == cachedStamp, cached != nil { return }

        if let dict = NSDictionary(contentsOf: url) as? [String: Any] {
            cached = CamGhostConfig.parse(dict)
        } else if cached == nil {
            cached = CamGhostConfig()
        }
        cachedStamp = stamp
    }

    private static func stamp(for url: URL) -> String {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let m = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let s = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        return "\(m)-\(s)"
    }

    public static func configURL() -> URL? {
        for u in candidateConfigURLs() where FileManager.default.fileExists(atPath: u.path) {
            return u
        }
        return nil
    }

    private static func candidateConfigURLs() -> [URL] {
        var urls: [URL] = []
        urls.append(URL(fileURLWithPath: "/var/mobile/Media/CamGhost/config.plist"))
        if let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            urls.append(doc.appendingPathComponent("CamGhost/config.plist"))
        }
        if let sup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            urls.append(sup.appendingPathComponent("CamGhost/config.plist"))
        }
        return urls
    }

    /// Thư mục chứa source.mov / source.jpg
    public static func assetDirectory() -> URL? {
        let media = URL(fileURLWithPath: "/var/mobile/Media/CamGhost", isDirectory: true)
        if FileManager.default.fileExists(atPath: media.path) { return media }

        if let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let d = doc.appendingPathComponent("CamGhost", isDirectory: true)
            if FileManager.default.fileExists(atPath: d.path) { return d }
        }
        if let sup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let d = sup.appendingPathComponent("CamGhost", isDirectory: true)
            if FileManager.default.fileExists(atPath: d.path) { return d }
        }
        return nil
    }

    public static func resolve(_ name: String) -> URL? {
        if name.hasPrefix("/") {
            return FileManager.default.fileExists(atPath: name) ? URL(fileURLWithPath: name) : nil
        }
        guard let dir = assetDirectory() else { return nil }
        let u = dir.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
}
