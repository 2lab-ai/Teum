//
//  OnboardingTutorialView.swift
//  App
//

import SwiftUI
import TeumApple
import TeumCore

// MARK: - Tutorial Page Model

struct TutorialPage {
    let id = UUID()
    let title: String
    let description: String
    let systemImageName: String
    let action: TutorialAction?

    enum TutorialAction {
        case setupWidget
        case createFirstNote
    }
}

// MARK: - Main Tutorial View

struct OnboardingTutorialView: View {
    @AppStorage("hasCompletedTutorial") private var hasCompletedTutorial = false
    @State private var currentPage = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    let isReviewing: Bool

    init(isReviewing: Bool = false) {
        self.isReviewing = isReviewing
    }

    let pages: [TutorialPage] = [
        TutorialPage(
            title: NSLocalizedString("tutorial_welcome_title", comment: ""),
            description: NSLocalizedString("tutorial_welcome_description", comment: ""),
            systemImageName: "calendar.badge.clock",
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_daynotes_title", comment: ""),
            description: NSLocalizedString("tutorial_daynotes_description", comment: ""),
            systemImageName: "square.and.pencil",
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_widgets_title", comment: ""),
            description: NSLocalizedString("tutorial_widgets_description", comment: ""),
            systemImageName: "apps.iphone",
            action: .setupWidget
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_dday_title", comment: ""),
            description: NSLocalizedString("tutorial_dday_description", comment: ""),
            systemImageName: "calendar.day.timeline.left",
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_sync_title", comment: ""),
            description: NSLocalizedString("tutorial_sync_description", comment: ""),
            systemImageName: "icloud.and.arrow.up",
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_customize_title", comment: ""),
            description: NSLocalizedString("tutorial_customize_description", comment: ""),
            systemImageName: "paintbrush.fill",
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_getstarted_title", comment: ""),
            description: NSLocalizedString("tutorial_getstarted_description", comment: ""),
            systemImageName: "checkmark.circle.fill",
            action: .createFirstNote
        ),
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                // Background
                Color("backgroundPrimary")
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Keep Skip reachable on first launch as well as when reviewing.
                    Group {
                        HStack {
                            Spacer()
                            Button(action: completeOnboarding) {
                                Text(NSLocalizedString("button_skip", comment: ""))
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(Color.secondary.opacity(0.1))
                                    .cornerRadius(20)
                            }
                            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                            .padding()
                        }
                    }

                    // Content
                    TabView(selection: $currentPage) {
                        ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                            TutorialPageView(page: page)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                    .animation(.easeInOut, value: currentPage)

                    // Navigation
                    VStack(spacing: 12) {
                        // Page indicator
                        PageIndicator(currentPage: currentPage, totalPages: pages.count)
                            .padding(.horizontal)

                        // Navigation buttons
                        HStack(spacing: 16) {
                            if currentPage > 0 {
                                Button(
                                    action: {
                                        withAnimation {
                                            currentPage -= 1
                                        }
                                    },
                                    label: {
                                        HStack {
                                            Image(systemName: "chevron.left")
                                            Text(NSLocalizedString("button_previous", comment: ""))
                                                .lineLimit(1).minimumScaleFactor(0.6)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding()
                                        .background(Color.secondary.opacity(0.1))
                                        .cornerRadius(16)
                                    }
                                )
                            }

                            Button(
                                action: {
                                    if currentPage < pages.count - 1 {
                                        withAnimation {
                                            currentPage += 1
                                        }
                                    } else {
                                        completeOnboarding()
                                    }
                                },
                                label: {
                                    HStack {
                                        Text(currentPage < pages.count - 1 ? NSLocalizedString("action_next", comment: "") : NSLocalizedString("action_get_started", comment: ""))
                                            .lineLimit(1).minimumScaleFactor(0.6)
                                        // Beside Previous on a small phone, large text needs the arrow's room.
                                        if !typeSize.isAccessibilitySize {
                                            Image(systemName: currentPage < pages.count - 1
                                                ? "chevron.right"
                                                : "arrow.right.circle.fill")
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding()
                                    .background(Color("textPrimary"))
                                    .foregroundColor(Color("backgroundPrimary"))
                                    .cornerRadius(16)
                                }
                            )
                        }
                        .padding(.horizontal)
                        .font(.headline)
                        // At the largest sizes leave the room to the page the buttons belong to.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .padding(.bottom, 16)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func completeOnboarding() {
        if !isReviewing {
            hasCompletedTutorial = true
            // If the last page action is to create first note, open the appropriate URL
            if currentPage == pages.count - 1,
               let action = pages[currentPage].action,
               case .createFirstNote = action
            {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    UIApplication.shared.open(DeepLink.quickNote(template: nil).url)
                }
            }
        }
        dismiss()
    }
}

// MARK: - Tutorial Page View

struct TutorialPageView: View {
    let page: TutorialPage

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 20) {
                    ZStack {
                        Canvas { context, size in
                            let step = size.width / 17
                            for row in 0 ..< 9 {
                                for col in 0 ..< 17 {
                                    let x = CGFloat(col - 8)
                                    let y = CGFloat(row - 4)
                                    guard x * x + y * y > 16 else { continue }
                                    let cell = CGRect(x: CGFloat(col) * step, y: CGFloat(row) * step,
                                                      width: step, height: step)
                                    let shade = Color.primary.opacity(col < 8 ? 0.24 : 0.10)
                                    context.fill(Path(ellipseIn: cell.insetBy(dx: step * 0.32, dy: step * 0.32)),
                                                 with: .color(shade))
                                }
                            }
                        }
                        .aspectRatio(17.0 / 9.0, contentMode: .fit)
                        Image(systemName: page.systemImageName)
                            .font(.system(size: 45, weight: .medium))
                            .foregroundStyle(Color("backgroundPrimary"))
                            .frame(width: 98, height: 98)
                            .background(Color("textPrimary"), in: Circle())
                    }
                    .frame(maxWidth: 306)
                    .accessibilityHidden(true)
                    VStack(spacing: 12) {
                        Text(page.title)
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(page.description)
                            .font(.body)
                            .lineSpacing(4)
                            .foregroundStyle(Color("textSecondary"))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if let action = page.action {
                        ActionButton(action: action)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: - Action Button

struct ActionButton: View {
    let action: TutorialPage.TutorialAction

    var body: some View {
        switch action {
        // iOS has no link that opens the widget gallery: say how to add one.
        case .setupWidget:
            Text(NSLocalizedString("widget_add_instruction", comment: ""))
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color("backgroundSecondary"))
                .cornerRadius(16)

        case .createFirstNote: EmptyView() // Handled by the main Get Started button
        }
    }
}

// MARK: - Page Indicator

struct PageIndicator: View {
    let currentPage: Int
    let totalPages: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0 ..< totalPages, id: \.self) { index in
                Circle()
                    .fill(index == currentPage ? Color("textPrimary") : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
                    .scaleEffect(index == currentPage ? 1.2 : 1.0)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: currentPage)
            }
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Preview

struct OnboardingTutorialView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            OnboardingTutorialView()
                .previewDisplayName("First Launch")

            OnboardingTutorialView(isReviewing: true)
                .previewDisplayName("Review Mode")

            OnboardingTutorialView()
                .preferredColorScheme(.dark)
                .previewDisplayName("Dark Mode")
        }
    }
}
