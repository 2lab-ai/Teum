//
//  LocalizationHelper.swift
//  App
//
//  Global override for NSLocalizedString to use LanguageService
//

import TeumApple
import Foundation

// Override NSLocalizedString to use LanguageService.shared
// This function will have higher priority than Foundation's NSLocalizedString
// because it's defined in the app's module
public func NSLocalizedString(_ key: String, comment: String) -> String {
    LanguageService.shared.localizedString(for: key, comment: comment)
}

// Also provide a variant without comment parameter for convenience
public func NSLocalizedString(_ key: String) -> String {
    LanguageService.shared.localizedString(for: key, comment: "")
}

// For cases where bundle parameter is used (like in tests)
public func NSLocalizedString(_ key: String, bundle: Bundle, comment: String) -> String {
    // For test bundles, use the standard localization
    // Otherwise use LanguageService
    if bundle != Bundle.main {
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
    return LanguageService.shared.localizedString(for: key, comment: comment)
}

// For String format cases
public func NSLocalizedString(_ key: String, tableName: String?, bundle: Bundle, value: String, comment: String) -> String {
    if bundle != Bundle.main {
        return bundle.localizedString(forKey: key, value: value, table: tableName)
    }
    return LanguageService.shared.localizedString(for: key, comment: comment)
}
