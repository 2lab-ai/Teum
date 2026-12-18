//
//  MediaGalleryView.swift
//  App
//
//  Full-screen media viewer with swipe navigation

import AVKit
import TeumCore
import TeumApple
import SwiftUI
import UIKit

/// Full-screen gallery view for media attachments
public struct MediaGalleryView: View {
    @ObservedObject var mediaService: MediaApplicationService
    @Binding var selectedMediaId: UUID?
    let noteId: UUID
    let onTextOverlayTap: (MediaAttachment) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentIndex: Int = 0
    @State private var dragOffset: CGSize = .zero
    @State private var isDragging = false
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0

    // Haptic feedback
    private let impactFeedback = UIImpactFeedbackGenerator(style: .light)

    public init(
        mediaService: MediaApplicationService,
        selectedMediaId: Binding<UUID?>,
        noteId: UUID,
        onTextOverlayTap: @escaping (MediaAttachment) -> Void = { _ in }
    ) {
        self.mediaService = mediaService
        _selectedMediaId = selectedMediaId
        self.noteId = noteId
        self.onTextOverlayTap = onTextOverlayTap
    }

    public var body: some View {
        ZStack {
            // Natural blurred backdrop with a light dim
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .overlay(Color.black.opacity(0.12).ignoresSafeArea())
            if let selectedId = selectedMediaId,
               let initialIndex = mediaService.selectedMedia.firstIndex(where: { $0.id == selectedId })
            {
                TabView(selection: $currentIndex) {
                    ForEach(Array(mediaService.selectedMedia.indices), id: \.self) { index in
                        let media = mediaService.selectedMedia[index]
                        MediaGalleryItemView(
                            media: media,
                            zoomScale: $zoomScale,
                            lastZoomScale: $lastZoomScale,
                            mediaService: mediaService
                        )
                        .tag(index)
                        .onTapGesture(count: 2) {
                            handleDoubleTap()
                        }
                    }
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .automatic))
                .indexViewStyle(PageIndexViewStyle(backgroundDisplayMode: .automatic))
                .onAppear {
                    currentIndex = initialIndex
                }
                .onChange(of: currentIndex) { _, newValue in
                    impactFeedback.impactOccurred()
                    if newValue < mediaService.selectedMedia.count {
                        selectedMediaId = mediaService.selectedMedia[newValue].id
                    }
                }
            }
        }
        .gesture(
            DragGesture()
                .onChanged { value in
                    // While zoomed in, use per-image panning; ignore global drag-to-dismiss
                    guard zoomScale <= 1.0 else { return }
                    if !isDragging { isDragging = true }
                    dragOffset = value.translation
                }
                .onEnded { value in
                    // While zoomed in, ignore global dismiss gesture
                    guard zoomScale <= 1.0 else { isDragging = false; return }
                    isDragging = false
                    // Dismiss with swipe down
                    if value.translation.height > 100 {
                        impactFeedback.impactOccurred()
                        dismiss()
                    } else {
                        withAnimation(.spring()) { dragOffset = .zero }
                    }
                }
        )
        .offset(y: dragOffset.height)
        .opacity(isDragging ? 1 - Double(abs(dragOffset.height) / 500) : 1)
        .onDisappear {}
        // Show close button only when zoomed (panning state)
        .overlay(alignment: .topLeading) {
            if zoomScale > 1.0 {
                Button(action: { impactFeedback.impactOccurred(); dismiss() }) {
                    Text("❌")
                        .font(.system(size: 18, weight: .semibold))
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                        .accessibilityLabel(Text(NSLocalizedString("close", comment: "")))
                }
                .tint(.white)
                .padding(.top, 16)
                .padding(.leading, 16)
            }
        }
    }

    private func handleDoubleTap() {
        withAnimation(.spring()) {
            if zoomScale > 1 {
                zoomScale = 1
                lastZoomScale = 1
            } else {
                zoomScale = 2
                lastZoomScale = 2
            }
        }
        impactFeedback.impactOccurred()
    }

    // All top and bottom buttons removed per request; dismiss via drag-down.
}

// MARK: - Media Gallery Item View

struct MediaGalleryItemView: View {
    let media: MediaAttachment
    @Binding var zoomScale: CGFloat
    @Binding var lastZoomScale: CGFloat
    let mediaService: MediaApplicationService

    @State private var mediaContent: MediaContent?
    @State private var isLoading = true
    @State private var localPlayer: AVPlayer?
    @EnvironmentObject private var mediaManager: MediaManager
    // Panning state for zoomed images
    @State private var contentOffset: CGSize = .zero
    @State private var accumulatedOffset: CGSize = .zero

    enum MediaContent {
        case image(UIImage)
        case video(URL)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    switch mediaContent {
                    case let .image(image):
                        // Size the view to the image. When zoomed, allow full screen usage (no margins).
                        let available: CGSize = (zoomScale > 1.0001)
                            ? proxy.size
                            : CGSize(width: max(proxy.size.width - 40, 0), height: max(proxy.size.height - 160, 0))
                        let imgSize = image.size
                        let widthRatio = available.width / max(imgSize.width, 1)
                        let heightRatio = available.height / max(imgSize.height, 1)
                        let scale = min(widthRatio, heightRatio, 1)
                        let targetWidth = max(min(imgSize.width * scale, available.width), 1)
                        let targetHeight = max(min(imgSize.height * scale, available.height), 1)

                        Group {
                            if zoomScale > 1.0001 {
                                ZoomedImageView(
                                    image: image,
                                    targetWidth: targetWidth,
                                    targetHeight: targetHeight,
                                    zoomScale: $zoomScale,
                                    lastZoomScale: $lastZoomScale,
                                    contentOffset: $contentOffset,
                                    accumulatedOffset: $accumulatedOffset
                                )
                            } else {
                                NormalCardImageView(
                                    image: image,
                                    targetWidth: targetWidth,
                                    targetHeight: targetHeight,
                                    zoomScale: $zoomScale,
                                    contentOffset: $contentOffset
                                )
                            }
                        }
                        .onLongPressGesture(minimumDuration: 0.4) {
                            // Copy current image to clipboard
                            let pasteboard = PasteboardService()
                            pasteboard.pasteImage(image)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                    case let .video(url):
                        // Constrain video to a reasonable card size; keep outside blurred
                        let maxWidth = max(proxy.size.width - 40, 0)
                        let maxHeight = max(proxy.size.height - 160, 0)
                        // Default to 16:9 if we can't infer natural size here
                        let defaultAspect: CGFloat = 16.0 / 9.0
                        let widthForAspect = min(maxWidth, maxHeight * defaultAspect)
                        let heightForAspect = widthForAspect / defaultAspect

                        VideoPlayer(player: localPlayer)
                            .frame(width: widthForAspect, height: heightForAspect)
                            .background(
                                RoundedRectangle(cornerRadius: 20)
                                    .fill(Color.white.opacity(0.06))
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                            .onAppear {
                                setupVideoPlayer(with: url)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                    case .none:
                        ContentUnavailableView(
                            NSLocalizedString("media_not_available", comment: ""),
                            systemImage: "photo.badge.exclamationmark",
                            description: Text(NSLocalizedString("media_unable_to_load", comment: ""))
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                }

                // Display text overlay if present
                if let textOverlay = media.textOverlay, !textOverlay.isEmpty {
                    VStack {
                        Spacer()
                        Text(textOverlay)
                            .font(.body)
                            .foregroundColor(.white)
                            .padding()
                            .background(
                                Color.black.opacity(0.7)
                                    .cornerRadius(8)
                            )
                            .padding()
                    }
                }
            }
        }
        .onAppear {
            loadMedia()
        }
        .onChange(of: zoomScale) { _, newValue in
            if newValue <= 1.0001 {
                contentOffset = .zero
                accumulatedOffset = .zero
            }
        }
    }

    private func loadMedia() {
        Task {
            if media.type == .image {
                // Prefer optimized, then original, then thumbnail for full-screen display
                if let uiImage = await mediaManager.loadImage(
                    for: media,
                    preferredVersions: [.optimized, .original, .thumbnail]
                ) {
                    await MainActor.run {
                        mediaContent = .image(uiImage)
                        isLoading = false
                    }
                } else {
                    await MainActor.run {
                        mediaContent = .image(createPlaceholderImage())
                        isLoading = false
                    }
                }
            } else {
                // Video: use original file if available
                if let url = mediaManager.getMediaURL(for: media, version: .original) {
                    await MainActor.run {
                        mediaContent = .video(url)
                        isLoading = false
                    }
                } else {
                    await MainActor.run {
                        isLoading = false
                    }
                }
            }
        }
    }

    private func createPlaceholderImage() -> UIImage {
        let size = CGSize(width: 400, height: 600)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            UIColor.systemGray6.setFill()
            context.fill(CGRect(origin: .zero, size: size))

            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = .center

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24),
                .paragraphStyle: paragraphStyle,
                .foregroundColor: UIColor.systemGray,
            ]

            let text = NSLocalizedString("sample_image_text", comment: "")
            let textSize = text.size(withAttributes: attrs)
            let textRect = CGRect(
                x: (size.width - textSize.width) / 2,
                y: (size.height - textSize.height) / 2,
                width: textSize.width,
                height: textSize.height
            )

            text.draw(in: textRect, withAttributes: attrs)
        }
    }

    private func setupVideoPlayer(with url: URL) {
        localPlayer = AVPlayer(url: url)
    }
}

// Removed custom controls and share sheet for a clean dialog-like viewer.

// MARK: - Subviews to simplify type-checking

private struct ZoomedImageView: View {
    let image: UIImage
    let targetWidth: CGFloat
    let targetHeight: CGFloat
    @Binding var zoomScale: CGFloat
    @Binding var lastZoomScale: CGFloat
    @Binding var contentOffset: CGSize
    @Binding var accumulatedOffset: CGSize

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .aspectRatio(contentMode: .fit)
            .frame(width: targetWidth, height: targetHeight)
            .scaleEffect(zoomScale)
            .offset(contentOffset)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard zoomScale > 1 else { return }
                        let overflowX = max((targetWidth * zoomScale - targetWidth) / 2, 0)
                        let overflowY = max((targetHeight * zoomScale - targetHeight) / 2, 0)
                        let newX = accumulatedOffset.width + value.translation.width
                        let newY = accumulatedOffset.height + value.translation.height
                        let clampedX = min(max(newX, -overflowX), overflowX)
                        let clampedY = min(max(newY, -overflowY), overflowY)
                        contentOffset = CGSize(width: clampedX, height: clampedY)
                    }
                    .onEnded { value in
                        guard zoomScale > 1 else { return }
                        let overflowX = max((targetWidth * zoomScale - targetWidth) / 2, 0)
                        let overflowY = max((targetHeight * zoomScale - targetHeight) / 2, 0)
                        let newX = accumulatedOffset.width + value.translation.width
                        let newY = accumulatedOffset.height + value.translation.height
                        let clampedX = min(max(newX, -overflowX), overflowX)
                        let clampedY = min(max(newY, -overflowY), overflowY)
                        accumulatedOffset = CGSize(width: clampedX, height: clampedY)
                        contentOffset = accumulatedOffset
                    }
            )
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        let delta = value / lastZoomScale
                        lastZoomScale = value
                        let newScale = min(max(zoomScale * delta, 1), 1000)
                        if zoomScale != 0 {
                            let ratio = newScale / max(zoomScale, 0.0001)
                            contentOffset = CGSize(width: contentOffset.width * ratio, height: contentOffset.height * ratio)
                            accumulatedOffset = CGSize(width: accumulatedOffset.width * ratio, height: accumulatedOffset.height * ratio)
                        }
                        zoomScale = newScale
                    }
                    .onEnded { _ in
                        lastZoomScale = 1
                        if zoomScale <= 1.0001 {
                            zoomScale = 1
                            contentOffset = .zero
                            accumulatedOffset = .zero
                        }
                    }
            )
    }
}

private struct NormalCardImageView: View {
    let image: UIImage
    let targetWidth: CGFloat
    let targetHeight: CGFloat
    @Binding var zoomScale: CGFloat
    @Binding var contentOffset: CGSize

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .aspectRatio(contentMode: .fit)
            .frame(width: targetWidth, height: targetHeight)
            .scaleEffect(zoomScale)
            .offset(contentOffset)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 20, y: 10)
            .contentShape(Rectangle())
    }
}
