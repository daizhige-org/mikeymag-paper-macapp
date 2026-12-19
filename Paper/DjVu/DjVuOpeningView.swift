import SwiftUI

/// Shown over the reader while DjVu files are being prepared.
struct DjVuOpeningView: View {
    let filename: String
    let percent: Int
    let waitingCount: Int
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("正在打开 \(filename)")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                ProgressView(value: Double(percent), total: 100)
                    .progressViewStyle(.linear)
                    .accessibilityLabel("正在打开 \(filename)")
                if waitingCount > 0 {
                    Text("还有 \(waitingCount) 个文件等待打开")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Button("取消", action: cancel)
                .controlSize(.small)
        }
        .padding(12)
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12)))
        .padding(.bottom, 24)
    }
}
