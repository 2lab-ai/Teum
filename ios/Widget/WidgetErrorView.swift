//
//  WidgetErrorView.swift
//  Widget
//
//  Fallback view for widget errors
//

import SwiftUI
import WidgetKit

struct WidgetErrorView: View {
    let widgetName: String
    let error: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30))
                .foregroundColor(.primary)

            Text(widgetName)
                .font(.caption)
                .fontWeight(.semibold)

            if let error {
                Text(error)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}

// MARK: - Safe Widget View Wrapper

struct SafeWidgetView<Content: View>: View {
    let widgetName: String
    let content: () -> Content
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ZStack {
            // 실제 콘텐츠
            content()
        }
        // In tinted mode, keep container background clear so content is visible
        .safeWidgetBackground(renderingMode == .accented ? .clear : Color(.systemBackground))
    }
}

// MARK: - Widget Background Modifier (iOS 17+)

extension View {
    func safeWidgetBackground(_ color: Color) -> some View {
        if #available(iOS 17.0, *) {
            return self.containerBackground(color, for: .widget)
        } else {
            return background(color)
        }
    }
}
