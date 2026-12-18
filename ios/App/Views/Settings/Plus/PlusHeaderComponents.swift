//
//  PlusHeaderComponents.swift
//  App
//
//  Plus Subscription header and status components

import TeumApple
import SwiftUI

// MARK: - Header View

struct PlusHeaderView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "crown.fill")
                .font(.system(size: 60))
                .foregroundColor(.purple)
                .padding()
                .background(
                    Circle()
                        .fill(Color.purple.opacity(0.1))
                )

            Text(NSLocalizedString("settings.vip.unlock_potential", comment: ""))
                .font(.title)
                .fontWeight(.bold)

            Text(NSLocalizedString("settings.vip.header_description", comment: ""))
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

// MARK: - Current Status View

struct CurrentPlusStatusView: View {
    let status: SubscriptionManager.PlusStatus

    var body: some View {
        HStack {
            Label(NSLocalizedString("settings.vip.current_plan", comment: ""), systemImage: "checkmark.circle.fill")
                .foregroundColor(.green)

            Spacer()

            Text(status.displayName)
                .fontWeight(.medium)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.green.opacity(0.1))
        )
    }
}
