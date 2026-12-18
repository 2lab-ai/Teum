//
//  MediaPickerCoordinator.swift
//  App
//
//  SwiftUI wrapper for PHPickerViewController

import TeumCore
import TeumApple
import PhotosUI
import SwiftUI

/// Structure representing selected media item
public struct MediaPickerItem {
    public let data: Data
    public let type: MediaAttachment.MediaType
    public let fileName: String?
}

/// Coordinator for PHPickerViewController to integrate with SwiftUI
public struct MediaPickerCoordinator: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let maxSelection: Int
    let onSelection: ([MediaPickerItem]) async -> Void

    public init(
        isPresented: Binding<Bool>,
        maxSelection: Int = 10,
        onSelection: @escaping ([MediaPickerItem]) async -> Void
    ) {
        _isPresented = isPresented
        self.maxSelection = maxSelection
        self.onSelection = onSelection
    }

    public func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())

        // Configure picker
        configuration.selectionLimit = maxSelection
        // Photos only (`.prd/01-spec.md` §3.1: up to 10 images per note; D8).
        configuration.filter = .images
        configuration.preferredAssetRepresentationMode = .current
        configuration.selection = .ordered

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator

        return picker
    }

    public func updateUIViewController(_: PHPickerViewController, context _: Context) {
        // No updates needed
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: MediaPickerCoordinator

        init(_ parent: MediaPickerCoordinator) {
            self.parent = parent
        }

        public func picker(_: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            // Dismiss picker immediately
            parent.isPresented = false

            // Process results if any
            guard !results.isEmpty else { return }

            Task {
                var mediaItems: [MediaPickerItem] = []

                for result in results {
                    // Get the item provider
                    let itemProvider = result.itemProvider

                    // Determine media type and load data
                    if itemProvider.canLoadObject(ofClass: UIImage.self) {
                        // Handle image
                        await loadImage(from: itemProvider,
                                        suggestedName: result.itemProvider.suggestedName)
                        { data, fileName in
                            mediaItems.append(MediaPickerItem(data: data, type: .image, fileName: fileName))
                        }
                    }
                }

                // Call the selection handler
                if !mediaItems.isEmpty {
                    await parent.onSelection(mediaItems)
                }
            }
        }

        private func loadImage(
            from itemProvider: NSItemProvider,
            suggestedName: String?,
            completion: @escaping (Data, String?) -> Void
        ) async {
            await withCheckedContinuation { continuation in
                itemProvider.loadObject(ofClass: UIImage.self) { image, error in
                    if let error {
                        MonoLogger.userInterface.error("Error loading image: \(error)")
                        continuation.resume()
                        return
                    }

                    guard let image = image as? UIImage else {
                        continuation.resume()
                        return
                    }

                    // Convert to JPEG data with compression
                    if let data = image.jpegData(compressionQuality: 0.9) {
                        let fileName = suggestedName ?? "photo_\(Int(Date().timeIntervalSince1970)).jpg"
                        completion(data, fileName)
                    }

                    continuation.resume()
                }
            }
        }
    }
}

// MARK: - SwiftUI View Extension

public extension View {
    /// Present a media picker
    func mediaPicker(
        isPresented: Binding<Bool>,
        maxSelection: Int = 10,
        onSelection: @escaping ([MediaPickerItem]) async -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            MediaPickerCoordinator(
                isPresented: isPresented,
                maxSelection: maxSelection,
                onSelection: onSelection
            )
            .ignoresSafeArea()
        }
    }
}

// MARK: - Permission Helper

public enum MediaPickerPermission {
    /// Check photo library permission status
    public static func checkPhotoLibraryPermission() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)

        if status == .notDetermined {
            return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }

        return status
    }

    /// Request photo library permission if needed
    public static func requestPermissionIfNeeded() async -> Bool {
        let status = await checkPhotoLibraryPermission()

        switch status {
        case .authorized, .limited:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            // This shouldn't happen as we request in checkPhotoLibraryPermission
            return false
        @unknown default:
            return false
        }
    }

    /// Show settings alert for denied permission
    public static func showPermissionDeniedAlert(in viewController: UIViewController) {
        let alert = UIAlertController(
            title: "Photo Library Access Required",
            message: "Please grant photo library access in Settings to select media.",
            preferredStyle: .alert
        )

        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Settings", style: .default) { _ in
            if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(settingsURL)
            }
        })

        viewController.present(alert, animated: true)
    }
}
