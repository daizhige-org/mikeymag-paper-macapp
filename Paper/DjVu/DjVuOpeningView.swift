import SwiftUI

/// Shown over the reader while it waits for a DjVu file. Short waits show nothing.
struct DjVuOpeningView: View {
    let title: String
    /// nil when the remaining time is unknown.
    let percent: Int?
    var waitingCount = 0
    let cancel: () -> Void
    @State private var isShown = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                ProgressView(value: percent.map(Double.init), total: 100)
                    .progressViewStyle(.linear)
                    .accessibilityLabel(title)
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
        .opacity(isShown ? 1 : 0)
        .allowsHitTesting(isShown)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            isShown = true
        }
    }
}
