//
//  PageFloatingControlsView.swift
//  Paper
//

import SwiftUI

/// Room that hover areas over the PDF leave free, because they would take the clicks for its scroll bars.
let pdfScrollBarMargin = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)

struct PageFloatingControlsView: View {
    let currentPageNumber: Int
    let totalPageCount: Int
    let jumpToPage: (Int) -> Void

    @State private var isHovered: Bool = false
    @State private var isEditingPageNumber: Bool = false
    @State private var pageInputText: String = ""

    @FocusState private var isPageInputFocused: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())

            if isHovered || isEditingPageNumber {
                pageIndicatorView
                    .padding(.trailing, 18 - pdfScrollBarMargin)
                    .padding(.bottom, 18 - pdfScrollBarMargin)

                VStack(spacing: 4) {
                    jumpButton("arrow.up.to.line", title: "到第一页", page: 1)
                    jumpButton("arrow.down.to.line", title: "到最后一页", page: totalPageCount)
                }
                    .padding(.trailing, 28 - pdfScrollBarMargin)
                    .padding(.bottom, 64 - pdfScrollBarMargin)
            }
        }
        .frame(width: 190 - pdfScrollBarMargin, height: 140 - pdfScrollBarMargin)
        .onHover { hovering in
            isHovered = hovering
        }
        .padding([.trailing, .bottom], pdfScrollBarMargin)
        .zIndex(10)
    }

    private var pageIndicatorView: some View {
        Group {
            if isEditingPageNumber {
                pageLabel
            } else {
                Button(action: beginPageEditing) {
                    pageLabel.contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("跳转到页码")
                .accessibilityValue("\(currentPageNumber) / \(totalPageCount)")
            }
        }
    }

    private var pageLabel: some View {
        HStack(spacing: 4) {
            if isEditingPageNumber {
                TextField("", text: $pageInputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium, design: .default))
                    .frame(width: 42)
                    .multilineTextAlignment(.center)
                    .focused($isPageInputFocused)
                    .onSubmit {
                        confirmPageJump()
                    }
                    .onChange(of: isPageInputFocused) { _, focused in
                        if !focused && isEditingPageNumber {
                            cancelPageEditing()
                        }
                    }
            } else {
                Text("\(currentPageNumber)")
                    .font(.system(size: 14, weight: .medium, design: .default))
                    .foregroundColor(.primary)
                    .padding(.horizontal, 3)
            }

            Text("/")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)

            Text("\(totalPageCount)")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.22))
        )
    }

    private func jumpButton(_ icon: String, title: String, page: Int) -> some View {
        Button {
            jumpToPage(page)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color.gray.opacity(0.62))
                .frame(width: 29, height: 29)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .disabled(totalPageCount < 1)
    }

    private func beginPageEditing() {
        pageInputText = ""
        isEditingPageNumber = true

        DispatchQueue.main.async {
            isPageInputFocused = true
        }
    }

    private func cancelPageEditing() {
        isEditingPageNumber = false
        pageInputText = ""
    }

    private func confirmPageJump() {
        let trimmed = pageInputText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let targetPage = Int(trimmed),
              targetPage >= 1,
              targetPage <= totalPageCount else {
            cancelPageEditing()
            return
        }

        jumpToPage(targetPage)

        isEditingPageNumber = false
        pageInputText = ""
        isPageInputFocused = false
    }
}
