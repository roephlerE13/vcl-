//
//  CameraTestView.swift
//  GhostCam
//
//  Tab 2: mở camera thật để xem hook có chèn frame giả không.
//

import SwiftUI

struct CameraTestView: View {

    @StateObject private var probe = CameraProbe()
    @ObservedObject private var store = SourceStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {

                HStack {
                    Circle()
                        .fill(store.dylibLoaded ? Color.green : Color.orange)
                        .frame(width: 9, height: 9)
                    Text(store.dylibLoaded ? "dylib đã nạp" : "dylib chưa nạp")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(probe.isRunning ? "camera đang chạy" : "camera dừng")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.black)
                    if let frame = probe.frame {
                        Image(uiImage: frame)
                            .resizable()
                            .scaledToFit()
                            .cornerRadius(14)
                    } else {
                        Text("chưa có frame")
                            .foregroundColor(.gray)
                    }
                }
                .frame(height: 300)

                Text("Khung trên lấy từ AVCaptureVideoDataOutput — đúng chỗ CamGhost chèn frame. "
                     + "Thấy video/ảnh bạn nạp là hook chạy đúng.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack(spacing: 10) {
                    Button("Bắt đầu") { probe.start() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Dừng") { probe.stop() }
                        .buttonStyle(PrimaryButtonStyle())
                }

                Button("Chụp ảnh (test photo hook)") { probe.capturePhoto() }
                    .buttonStyle(PrimaryButtonStyle())

                if let photo = probe.lastPhoto {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ảnh trả về từ AVCapturePhotoOutput")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 220)
                            .cornerRadius(10)
                    }
                }

                if !probe.errorText.isEmpty {
                    Text(probe.errorText)
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            }
            .padding(16)
        }
        .onAppear {
            store.reload()
            probe.start()
        }
        .onDisappear {
            probe.stop()
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(configuration.isPressed ? Color.blue.opacity(0.6) : Color.blue)
            .foregroundColor(.white)
            .cornerRadius(10)
    }
}
