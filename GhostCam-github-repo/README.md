# GhostCam — CamGhost build repo

Repo này dựa trên cấu trúc [ios-swiftui-app-template](https://github.com/hoangnd107/ios-swiftui-app-template)
(XcodeGen + GitHub Actions, build bằng runner macOS thật, **không cần Mac**),
nhưng được ghép thêm phần CamGhost:

1. **Build `CamGhost.dylib`** — dylib hook `AVCapture` để bơm video/ảnh vào camera.
2. **App demo GhostCam** — nơi nạp nguồn giả + test hook ngay trên máy, không cần jailbreak.
3. **Patch IPA** — tự build dylib rồi inject vào IPA **đã decrypt**, ra IPA cài được.

---

## Cấu trúc

```
.
├─ .github/workflows/
│  ├─ build-dylib.yml   # build CamGhost.dylib -> artifact
│  ├─ ios-build.yml     # build app demo -> IPA không ký -> artifact
│  ├─ patch-ipa.yml     # build dylib + inject vào IPA (link hoặc app demo)
│  ├─ release.yml       # push tag v* -> GitHub Release kèm IPA
│  └─ tests.yml         # unit test trên simulator (PR / chạy tay)
├─ Sources/             # app demo SwiftUI (XcodeGen lấy từ đây)
│  ├─ App/GhostCamApp.swift
│  └─ Features/
│     ├─ ContentView.swift      # 2 tab
│     ├─ SourceView.swift       # nạp video/ảnh + trạng thái
│     ├─ SourceStore.swift      # ghi Documents/CamGhost/{source.mov,config.plist}
│     ├─ MediaPicker.swift      # PHPicker
│     ├─ CameraTestView.swift   # màn test hook
│     └─ CameraProbe.swift      # AVCaptureSession + VideoDataOutput + PhotoOutput
├─ Tweak/                       # source dylib (KHÔNG nằm trong target app)
│  ├─ CamGhost.swift            # điểm khởi động
│  ├─ CamGhostConfig.swift      # đọc config.plist, hot reload
│  ├─ FrameSource.swift         # video lặp / ảnh -> CVPixelBuffer
│  ├─ CaptureUtils.swift
│  ├─ HookRegistry.swift        # swizzle runtime, không cần Substrate
│  ├─ CaptureHooks.swift        # hook VideoDataOutput + PhotoOutput
│  ├─ PickerHooks.swift         # hook UIImagePickerController
│  ├─ BiometricHooks.swift      # hook LAContext (tuỳ chọn)
│  ├─ CamGhostBootstrap.m       # constructor -> gọi sang Swift
│  └─ config.plist              # cấu hình mặc định
├─ Scripts/
│  ├─ build_dylib.sh            # swiftc -> build/CamGhost.dylib
│  ├─ build_ipa.sh              # xcodegen + xcodebuild -> IPA không ký
│  └─ inject_ipa.sh             # insert_dylib + đóng gói lại IPA
├─ project.yml                  # XcodeGen spec (nguồn duy nhất của project)
├─ VERSION
└─ Resources/Assets.xcassets    # icon + accent color
```

---

## Dùng thế nào

### 0. Đưa repo lên GitHub

Tạo repo mới từ template rồi thay nội dung bằng thư mục này, hoặc:

```bash
git init ghostcam && cd ghostcam
# copy toàn bộ file trong thư mục này vào đây
git add . && git commit -m "init"
git branch -M main
git remote add origin git@github.com:<ban>/ghostcam.git
git push -u origin main
```

> Repo **private** thì phút macOS bị tính ×10 (gói free ~200 phút macOS/tháng).
> Repo **public** thì free không giới hạn phút, nhưng source lộ.

### 1. Lấy `CamGhost.dylib`

Actions → **Build CamGhost dylib** → Run workflow → tải artifact `CamGhost-dylib`.

Workflow có bước verify thật: `file`, `otool -D` (phải là `@executable_path/CamGhost.dylib`),
`otool -l` (LC_BUILD_VERSION), `nm -gU | grep CamGhostStart`. Fail là biết ngay, không đoán.

### 2. Test end-to-end (không cần jailbreak, không cần app thật)

Actions → **Patch IPA (inject CamGhost)** → Run workflow, **để trống `ipa_url`**.

Nó sẽ: build dylib → build app demo → inject → artifact `patched-ipa`.

Cài IPA đó (TrollStore, hoặc Sideloadly/AltStore với Apple ID free), rồi:

1. Tab **Nguồn giả** → chọn video (quay sẵn mặt/khung cảnh) → lưu thành `source.mov`.
2. Tab **Test hook** → khung hình lấy từ `AVCaptureVideoDataOutput`.
   - Hiện **video bạn vừa nạp** → hook chạy đúng, pipeline hoạt động.
   - Vẫn hiện camera thật → xem mục Troubleshooting bên dưới.
3. Nút **Chụp ảnh** test luôn hook `AVCapturePhoto.fileDataRepresentation`
   (ảnh trả về phải là frame từ video, không phải ảnh camera).

Tab Nguồn giả cũng hiện `dylib đã nạp / chưa nạp` — kiểm tra bằng `dlsym("CamGhostStart")`.

### 3. Inject vào app thật

Actions → **Patch IPA (inject CamGhost)** → Run workflow:

- `ipa_url`: link tải trực tiếp IPA **đã decrypt** (IPA App Store còn mã hoá FairPlay → inject vào crash ngay, không phải lỗi hook)
- `binary_name`: để trống nếu tên binary trùng tên `.app` (ví dụ `Zalo.app/Zalo`)

Ra `out/<TenApp>_CamGhost.ipa` → cài bằng TrollStore (không cần ký), hoặc
Sideloadly/AltSignals với Apple ID free (7 ngày phải ký lại).

Đặt nguồn cho app đích: mở app một lần để nó tạo container, rồi chép vào

```
Documents/CamGhost/source.mov      # video lặp
Documents/CamGhost/source.jpg      # ảnh tĩnh (Mode = image)
Documents/CamGhost/config.plist    # cấu hình
```

- Máy thường: dùng app **Files** / iMazing / 3uTools / Filza (nếu có) để chép vào container app.
- Máy jailbreak: đặt ở `/var/mobile/Media/CamGhost/` — dùng chung cho mọi app.

Đổi `config.plist` là có hiệu lực sau ~1.5s, **không cần kill app** (ConfigStore tự so stamp file).

---

## config.plist

| Key | Kiểu | Ý nghĩa |
|---|---|---|
| `Enabled` | Bool | bật/tắt toàn bộ |
| `Mode` | `video` / `image` | nguồn frame |
| `VideoFile` | String | tên file trong thư mục CamGhost, hoặc đường dẫn tuyệt đối |
| `ImageFile` | String | như trên, cho ảnh |
| `Mirror` | Bool | lật ngang (camera trước thường bị ngược) |
| `ApplyToVideoOutput` | Bool | hook `AVCaptureVideoDataOutput` (call video: Zalo/WA/TG/Messenger/Zoom/Meet) |
| `ApplyToPhotoOutput` | Bool | hook `AVCapturePhoto.fileDataRepresentation` (chụp ảnh) |
| `ApplyToImagePicker` | Bool | hook `UIImagePickerController` (nhiều app eKYC xài cái này) |
| `BypassBiometrics` | Bool | `LAContext.evaluatePolicy` luôn trả true |
| `BundleAllowList` | Array | rỗng = mọi app; có bundle id = chỉ các app đó |

---

## Đổi tên / bundle id app demo

Sửa `project.yml`:

1. `name:` → tên app (workflow đọc tên từ đây, không phải sửa CI)
2. `PRODUCT_BUNDLE_IDENTIFIER`, `bundleIdPrefix`, `INFOPLIST_KEY_CFBundleDisplayName`
3. Target test `GhostCamTests` + bundle id của nó
4. Icon: thay `Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png` (1024×1024)

---

## Troubleshooting

**Cài xong mở app là văng ngay**
- IPA nguồn chưa decrypt (FairPlay) → phải lấy bản đã decrypt.
- Sai `binary_name` → xem tên file trong `Payload/Xxx.app/`.
- Bản Sideloadly: ký lại sau khi inject, đừng ký trước.

**Hook không ăn, khung vẫn là camera thật**
- `Enabled` phải `true`, `Mode` đúng, `source.mov` đúng thư mục (tab Nguồn giả hiện `CÓ` mới tính).
- App đích dùng pipeline khác `AVCaptureVideoDataOutput` (một số app tự decode bằng
  `AVAssetWriter`, hoặc WebRTC tự lấy từ `AVCaptureVideoPreviewLayer`).
  Gửi mình biết app nào + log `Console` là mình chỉnh hook cho khớp.
- Video hỏng/không đọc được: `FrameSource` chỉ thử lại 1 lần/giây, xem log `[CamGhost]`.

**Preview trong app đích vẫn là camera thật**
Đúng như thiết kế — preview layer không bị hook. **Bên kia** (người nhận) mới thấy frame giả.
Riêng màn Test hook của app demo thì hiện frame giả, vì nó vẽ từ `VideoDataOutput`.

**FaceTime không đổi được**
FaceTime chạy trong daemon `AVConference` ngoài process app → hook ở mức app không với tới.
Muốn chặn phải hook tầng `mediaserverd` = cần jailbreak.

---

## Lưu ý

- Runner CI **không chạy được trên máy thật** — build ra file, cài lên iPhone mới biết sống chết.
  Vì vậy mình để sẵn app demo để bạn tự verify trước khi inject vào app thật.
- Apple ID free: profile hết hạn sau **7 ngày**, ký lại. TrollStore thì không cần ký.
- Chỉ build arm64 (app App Store đều arm64; arm64e chỉ có ở binary hệ thống).
- iOS 12.2+ đã có Swift runtime trong shared cache → dylib Swift không cần nhúng `libswiftCore`.
