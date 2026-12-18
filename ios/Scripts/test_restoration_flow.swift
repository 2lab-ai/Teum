#!/usr/bin/env swift

import Foundation

// Static wiring checks only. The Swift package tests exercise the data path.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let views = "App/Views/Settings/GitHub"
let services = "Packages/TeumApple/Sources/TeumApple/GitHubSync"
let checks: [(String, String)] = [
    ("\(views)/GitHubPATInputView.swift", "detector.scanForBackupRepositories("),
    ("\(views)/GitHubPATInputView.swift", "BackupRepoListView("),
    ("\(views)/BackupRepoListView.swift", "SeedVerificationView("),
    ("\(views)/Components/SeedVerificationView.swift", "syncService.connectToBackup("),
    ("\(services)/GitHubSyncOperations.swift", "coordinator.synchronize("),
    ("\(services)/GitHubSyncCoordinator.swift", "NoteSyncPlan.resolve("),
]

for (file, symbol) in checks {
    let source = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
    guard source.contains(symbol) else {
        print("Missing \(symbol) in \(file)")
        exit(1)
    }
}
print("Verified \(checks.count) GitHub backup call sites.")
