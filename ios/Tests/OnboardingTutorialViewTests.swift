//
//  OnboardingTutorialViewTests.swift
//  MonoTests
//

@testable import Mono
import SwiftUI
import Testing

@Suite("OnboardingTutorialView Tests")
struct OnboardingTutorialViewTests {
    @Test("Tutorial pages are configured correctly")
    func tutorialPagesConfiguration() {
        let tutorial = OnboardingTutorialView()

        // Check that we have the expected number of pages
        #expect(tutorial.pages.count == 7)

        // Check page titles
        #expect(tutorial.pages[0].title == NSLocalizedString("tutorial_welcome_title", comment: ""))
        #expect(tutorial.pages[1].title == NSLocalizedString("tutorial_daynotes_title", comment: ""))
        #expect(tutorial.pages[2].title == NSLocalizedString("tutorial_widgets_title", comment: ""))
        #expect(tutorial.pages[3].title == NSLocalizedString("tutorial_dday_title", comment: ""))
        #expect(tutorial.pages[4].title == NSLocalizedString("tutorial_sync_title", comment: ""))
        #expect(tutorial.pages[5].title == NSLocalizedString("tutorial_customize_title", comment: ""))
        #expect(tutorial.pages[6].title == NSLocalizedString("tutorial_getstarted_title", comment: ""))

        // Check that last page has createFirstNote action
        if let lastPageAction = tutorial.pages.last?.action {
            if case .createFirstNote = lastPageAction {
                // Success - last page has the correct action
            } else {
                Issue.record("Last page should have createFirstNote action")
            }
        } else {
            Issue.record("Last page should have an action")
        }
    }

    @Test("Tutorial hasCompletedTutorial flag works")
    func tutorialCompletionFlag() {
        // Reset the flag
        UserDefaults.standard.set(false, forKey: "hasCompletedTutorial")

        // Check initial state
        #expect(UserDefaults.standard.bool(forKey: "hasCompletedTutorial") == false)

        // Set the flag
        UserDefaults.standard.set(true, forKey: "hasCompletedTutorial")

        // Check updated state
        #expect(UserDefaults.standard.bool(forKey: "hasCompletedTutorial") == true)

        // Clean up
        UserDefaults.standard.removeObject(forKey: "hasCompletedTutorial")
    }

    @Test("Tutorial localization keys exist")
    func tutorialLocalizationKeys() {
        let keys = [
            "tutorial_welcome_title",
            "tutorial_welcome_description",
            "tutorial_daynotes_title",
            "tutorial_daynotes_description",
            "tutorial_widgets_title",
            "tutorial_widgets_description",
            "tutorial_dday_title",
            "tutorial_dday_description",
            "tutorial_sync_title",
            "tutorial_sync_description",
            "tutorial_customize_title",
            "tutorial_customize_description",
            "tutorial_getstarted_title",
            "tutorial_getstarted_description",
        ]

        for key in keys {
            let localizedString = NSLocalizedString(key, comment: "")
            #expect(localizedString != key, "Localization key '\(key)' should have a translation")
        }
    }
}
