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
    let imageName: String?
    let systemImageName: String?
    let imageColor: Color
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
    @Environment(\.colorScheme) private var colorScheme

    let isReviewing: Bool

    init(isReviewing: Bool = false) {
        self.isReviewing = isReviewing
    }

    let pages: [TutorialPage] = [
        TutorialPage(
            title: NSLocalizedString("tutorial_welcome_title", comment: ""),
            description: NSLocalizedString("tutorial_welcome_description", comment: ""),
            imageName: nil,
            systemImageName: "calendar.badge.clock",
            imageColor: .accentColor,
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_daynotes_title", comment: ""),
            description: NSLocalizedString("tutorial_daynotes_description", comment: ""),
            imageName: "tutorial_screenshot",
            systemImageName: nil,
            imageColor: .blue,
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_widgets_title", comment: ""),
            description: NSLocalizedString("tutorial_widgets_description", comment: ""),
            imageName: nil,
            systemImageName: "apps.iphone",
            imageColor: .purple,
            action: .setupWidget
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_dday_title", comment: ""),
            description: NSLocalizedString("tutorial_dday_description", comment: ""),
            imageName: nil,
            systemImageName: "calendar.day.timeline.left",
            imageColor: .orange,
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_sync_title", comment: ""),
            description: NSLocalizedString("tutorial_sync_description", comment: ""),
            imageName: nil,
            systemImageName: "icloud.and.arrow.up",
            imageColor: .green,
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_customize_title", comment: ""),
            description: NSLocalizedString("tutorial_customize_description", comment: ""),
            imageName: nil,
            systemImageName: "paintbrush.fill",
            imageColor: .pink,
            action: nil
        ),
        TutorialPage(
            title: NSLocalizedString("tutorial_getstarted_title", comment: ""),
            description: NSLocalizedString("tutorial_getstarted_description", comment: ""),
            imageName: nil,
            systemImageName: "checkmark.circle.fill",
            imageColor: .accentColor,
            action: .createFirstNote
        ),
    ]

    var body: some View {
        NavigationView {
            ZStack {
                // Background
                Color("backgroundPrimary")
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Skip button: from the second page on, and on every page when reopened from Home or Settings
                    if currentPage > 0 || isReviewing {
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
                            .padding()
                        }
                    }

                    // Content
                    TabView(selection: $currentPage) {
                        ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                            TutorialPageView(page: page, isLastPage: index == pages.count - 1)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                    .animation(.easeInOut, value: currentPage)

                    // Navigation
                    VStack(spacing: 20) {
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
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding()
                                        .background(Color.secondary.opacity(0.1))
                                        .cornerRadius(12)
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
                                        Image(systemName: currentPage < pages.count - 1
                                            ? "chevron.right"
                                            : "arrow.right.circle.fill")
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding()
                                    .background(Color.accentColor)
                                    .foregroundColor(.white)
                                    .cornerRadius(12)
                                }
                            )
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 40)
                    }
                }
            }
            .navigationBarHidden(true)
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
    let isLastPage: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var isAnimating = false

    var body: some View {
        VStack(spacing: 30) {
            Spacer()

            // Image or Icon with animation
            if let imageName = page.imageName {
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: UIDevice.current.userInterfaceIdiom == .pad ? 400 : 300)
                    .cornerRadius(20)
                    .shadow(color: Color("textPrimary").opacity(0.1), radius: 10, x: 0, y: 5)
                    .padding(.horizontal, 40)
                    .scaleEffect(isAnimating ? 1.05 : 1.0)
                    .animation(
                        Animation.easeInOut(duration: 2.0)
                            .repeatForever(autoreverses: true),
                        value: isAnimating
                    )
            } else if let systemImageName = page.systemImageName {
                ZStack {
                    // Background circles animation
                    Circle()
                        .fill(page.imageColor.opacity(0.1))
                        .frame(width: 200, height: 200)
                        .scaleEffect(isAnimating ? 1.1 : 0.9)
                        .animation(
                            Animation.easeInOut(duration: 2.0)
                                .repeatForever(autoreverses: true),
                            value: isAnimating
                        )

                    Circle()
                        .fill(page.imageColor.opacity(0.05))
                        .frame(width: 240, height: 240)
                        .scaleEffect(isAnimating ? 0.9 : 1.1)
                        .animation(
                            Animation.easeInOut(duration: 2.5)
                                .repeatForever(autoreverses: true),
                            value: isAnimating
                        )

                    // Icon
                    Image(systemName: systemImageName)
                        .font(.system(size: 80))
                        .foregroundColor(page.imageColor)
                        .scaleEffect(isAnimating ? 1.0 : 0.95)
                        .animation(
                            Animation.easeInOut(duration: 1.5)
                                .repeatForever(autoreverses: true),
                            value: isAnimating
                        )
                }
            }

            // Title with fade-in animation
            Text(page.title)
                .font(.system(
                    size: UIDevice.current.userInterfaceIdiom == .pad ? 40 : 32,
                    weight: .bold,
                    design: .rounded
                ))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
                .opacity(isAnimating ? 1.0 : 0.0)
                .animation(.easeIn(duration: 0.5).delay(0.2), value: isAnimating)

            // Description with fade-in animation
            Text(page.description)
                .font(.system(size: UIDevice.current.userInterfaceIdiom == .pad ? 20 : 17))
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 40)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(isAnimating ? 1.0 : 0.0)
                .animation(.easeIn(duration: 0.5).delay(0.4), value: isAnimating)

            // Action button if needed
            if let action = page.action {
                ActionButton(action: action)
                    .padding(.horizontal, 40)
                    .opacity(isAnimating ? 1.0 : 0.0)
                    .animation(.easeIn(duration: 0.5).delay(0.6), value: isAnimating)
            }

            Spacer()
            Spacer()
        }
        .onAppear {
            withAnimation {
                isAnimating = true
            }
        }
        .onDisappear {
            isAnimating = false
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
                .background(Color.purple.opacity(0.1))
                .cornerRadius(12)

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
                    .fill(index == currentPage ? Color.accentColor : Color.secondary.opacity(0.3))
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
