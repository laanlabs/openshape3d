//
//  Localization.swift
//  openshape3d
//
//  Text shown to people that is built as a plain `String` — command titles,
//  status lines, error messages — goes through `L("...")`. SwiftUI's own
//  `Text("...")`, `Button("...")` and friends are translated by the system
//  and need nothing.
//
//  The English sentence is the key. Interpolated values are kept apart from
//  it, so a translation can move them: `L("Imported \(count) parts")` looks up
//  "Imported %@ parts" and fills in the number afterwards. In English the
//  result is exactly what the plain string literal produced.
//
//  The translations live in Localizable.xcstrings. scripts/l10n/extract.py
//  collects the keys from the source; scripts/l10n/check.py verifies every
//  key has every language. The web app runs this same code without an app
//  bundle and hands its table to `Localization.table` instead.
//

import Foundation

/// English text as written in the source, split into a lookup key and the
/// values interpolated into it.
nonisolated struct LocalizedText: ExpressibleByStringInterpolation, Sendable {
    var key: String
    var arguments: [String]

    init(key: String, arguments: [String] = []) {
        self.key = key
        self.arguments = arguments
    }

    init(stringLiteral value: String) {
        key = value.contains("%") ? value.replacingOccurrences(of: "%", with: "%%") : value
        arguments = []
    }

    init(stringInterpolation: StringInterpolation) {
        key = stringInterpolation.key
        arguments = stringInterpolation.arguments
    }

    nonisolated struct StringInterpolation: StringInterpolationProtocol, Sendable {
        var key = ""
        var arguments: [String] = []

        init(literalCapacity: Int, interpolationCount: Int) {
            key.reserveCapacity(literalCapacity + interpolationCount * 2)
            arguments.reserveCapacity(interpolationCount)
        }

        mutating func appendLiteral(_ literal: String) {
            key += literal.contains("%") ? literal.replacingOccurrences(of: "%", with: "%%") : literal
        }

        /// Any value, rendered the way a plain string literal would render it.
        mutating func appendInterpolation<T>(_ value: T) {
            key += "%@"
            arguments.append("\(value)")
        }
    }

    /// A sentence written across several literals: `L("one " + "two")`.
    static func + (lhs: LocalizedText, rhs: LocalizedText) -> LocalizedText {
        LocalizedText(key: lhs.key + rhs.key, arguments: lhs.arguments + rhs.arguments)
    }
}

/// The text in the person's language, or the English as written when there is
/// no translation.
nonisolated func L(_ text: LocalizedText) -> String {
    Localization.fill(Localization.translation(for: text.key), text.arguments)
}

/// A sentence that reads differently for one thing and for several.
nonisolated func LCount(_ count: Int, one: LocalizedText, other: LocalizedText) -> String {
    L(count == 1 ? one : other)
}

/// A `String(format:)` format in the person's language:
/// `String(format: LFormat("Within %.2f mm"), tolerance)`. The translation
/// keeps the same specifiers in the same order.
nonisolated func LFormat(_ format: String) -> String {
    Localization.translation(for: format)
}

/// Marks a name that is stored or compared in English (a material preset, an
/// environment) so it is collected for translation; returns it unchanged.
/// Show it with `LKey`.
nonisolated func LMark(_ text: LocalizedText) -> String {
    Localization.fill(text.key, text.arguments)
}

/// Translates a name that was marked with `LMark`, or a `title` that is an
/// enum's raw value. Anything unknown comes back as it went in.
nonisolated func LKey(_ english: String) -> String {
    let key = english.contains("%") ? english.replacingOccurrences(of: "%", with: "%%") : english
    return Localization.fill(Localization.translation(for: key), [])
}

nonisolated enum Localization {
    /// Translations for the current language where there is no app bundle to
    /// ask: the web build sets this when the page picks a language. Written
    /// once, before any text is drawn.
    nonisolated(unsafe) static var table: [String: String] = [:]

    /// The languages the app is translated into, as BCP 47 tags.
    static let languages = ["en", "de", "es", "fr", "ja", "ko", "zh-Hans"]

    static func translation(for key: String) -> String {
        #if canImport(Darwin)
        if table.isEmpty {
            return Bundle.main.localizedString(forKey: key, value: nil, table: nil)
        }
        #endif
        return table[key] ?? key
    }

    /// True when the app bundle has a translation entry for `key`.
    static func isKnown(_ key: String) -> Bool {
        #if canImport(Darwin)
        let missing = "\u{1}"
        return Bundle.main.localizedString(forKey: key, value: missing, table: nil) != missing
        #else
        return table[key] != nil
        #endif
    }

    /// English names that reach the screen through `LKey` because they are an
    /// enum's raw value (stored in documents, used by assistants), listed here
    /// so they are collected for translation.
    static let rawValueNames: [String] = [
        // BooleanOverride, BooleanKind
        LMark("Auto"), LMark("New Body"), LMark("Union"), LMark("Subtract"), LMark("Intersect"),
        LMark("union"), LMark("subtract"), LMark("intersect"),
        // PatternKind
        LMark("Linear"), LMark("Circular"),
        // VisualizationTab
        LMark("Materials"), LMark("Decals"), LMark("Environment"),
        // MaterialPreset.Category
        LMark("Metal"), LMark("Plastic"), LMark("Rubber"), LMark("Wood"), LMark("Glass"),
        LMark("Stone"), LMark("Ceramic"), LMark("Fabric"), LMark("Paint"), LMark("Emissive"),
        // AppCommand.Category
        LMark("Sketch"), LMark("Modeling"), LMark("Boolean"), LMark("Transform"), LMark("View"),
        LMark("Edit"), LMark("Project"),
        // CreateTool
        LMark("Extrude"), LMark("Revolve"), LMark("Sweep"), LMark("Loft"), LMark("Helix"),
    ]

    /// Puts `arguments` into `format`: `%@` takes the next one, `%2$@` the
    /// second, `%%` is a percent sign.
    static func fill(_ format: String, _ arguments: [String]) -> String {
        guard format.contains("%") else { return format }
        var out = ""
        out.reserveCapacity(format.count + arguments.reduce(0) { $0 + $1.count })
        var next = 0
        var index = format.startIndex
        while index < format.endIndex {
            let character = format[index]
            guard character == "%" else {
                out.append(character)
                index = format.index(after: index)
                continue
            }
            var cursor = format.index(after: index)
            guard cursor < format.endIndex else { out.append("%"); break }
            if format[cursor] == "%" {
                out.append("%")
                index = format.index(after: cursor)
                continue
            }
            if format[cursor] == "@" {
                if next < arguments.count { out += arguments[next] }
                next += 1
                index = format.index(after: cursor)
                continue
            }
            // %N$@
            var digits = ""
            while cursor < format.endIndex, format[cursor].isASCII, format[cursor].isNumber {
                digits.append(format[cursor])
                cursor = format.index(after: cursor)
            }
            if !digits.isEmpty, cursor < format.endIndex, format[cursor] == "$" {
                let at = format.index(after: cursor)
                if at < format.endIndex, format[at] == "@", let position = Int(digits) {
                    if position >= 1, position <= arguments.count { out += arguments[position - 1] }
                    index = format.index(after: at)
                    continue
                }
            }
            out.append("%")
            index = format.index(after: index)
        }
        return out
    }
}
