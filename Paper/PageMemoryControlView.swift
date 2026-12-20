//
//  PageMemoryControlView.swift
//  Paper
//

import SwiftUI

struct PageMemoryControlView: View {
    let rememberedPageNumber: Int?
    let jumpToRememberedPage: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())

            if isHovered, rememberedPageNumber != nil {
                memoryIndicatorView
                    .padding(.leading, 18)
                    .padding(.bottom, 18 - pdfScrollBarMargin)
            }
        }
        .frame(width: 270, height: 120 - pdfScrollBarMargin)
        .onHover { hovering in
            isHovered = hovering
        }
        .padding(.bottom, pdfScrollBarMargin)
        .zIndex(10)
    }

    private var memoryIndicatorView: some View {
        Button {
            jumpToRememberedPage()
        } label: {
            Text("\(rememberedPageNumber ?? 0)")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)
                .frame(minWidth: 42)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.22))
                )
        }
        .buttonStyle(.plain)
    }
}
