//
//  LocalizationTests.swift
//  openshape3dTests
//
//  `L("...")` must give exactly the English a plain string literal gives, the
//  placeholder filling must follow a translation that moves or drops a value,
//  and every name shown through `LKey` must be in the catalog in every
//  language.
//

import XCTest
@testable import openshape3d

@MainActor
final class LocalizationTests: XCTestCase {

    // MARK: - Keys and English

    func testALiteralIsItsOwnKey() {
        let text: LocalizedText = "Select a face first"
        XCTAssertEqual(text.key, "Select a face first")
        XCTAssertTrue(text.arguments.isEmpty)
        XCTAssertEqual(L("Select a face first"), "Select a face first")
    }

    func testInterpolatedValuesAreKeptApartFromTheSentence() {
        let count = 3
        let name = "Bracket"
        let text: LocalizedText = "Imported \(count) parts into “\(name)”"
        XCTAssertEqual(text.key, "Imported %@ parts into “%@”")
        XCTAssertEqual(text.arguments, ["3", "Bracket"])
    }

    /// Wrapping a literal must not change what English readers see: numbers,
    /// optionals and nested expressions render as the plain literal did.
    func testEnglishIsExactlyThePlainLiteral() {
        let distance = 12.5
        let count = 1234
        let optional: Int? = 7
        let ratio: Float = 0.25
        XCTAssertEqual(L("Offset \(distance) mm"), "Offset \(distance) mm")
        XCTAssertEqual(L("\(count) triangles"), "\(count) triangles")
        XCTAssertEqual(L("Value \(String(describing: optional))"), "Value \(String(describing: optional))")
        XCTAssertEqual(L("Ratio \(ratio), twice \(ratio * 2)"), "Ratio \(ratio), twice \(ratio * 2)")
        XCTAssertEqual(L("\(String(format: "%.2f", distance)) mm"), "12.50 mm")
    }

    func testAPercentSignSurvives() {
        let text: LocalizedText = "95% within \(2) mm"
        XCTAssertEqual(text.key, "95%% within %@ mm")
        XCTAssertEqual(L("95% within \(2) mm"), "95% within 2 mm")
        XCTAssertEqual(L("100% done"), "100% done")
        XCTAssertEqual(L("Value \("50%")"), "Value 50%")
    }

    func testLiteralsJoinedWithPlusAreOneSentence() {
        let name = "Body 1"
        let text: LocalizedText = "“\(name)” is an imported mesh — "
            + "simplify it before a boolean."
        XCTAssertEqual(text.key, "“%@” is an imported mesh — simplify it before a boolean.")
        XCTAssertEqual(text.arguments, ["Body 1"])
    }

    func testCountPicksTheSingularOrThePlural() {
        XCTAssertEqual(LCount(1, one: "\(1) face selected", other: "\(1) faces selected"), "1 face selected")
        XCTAssertEqual(LCount(4, one: "\(4) face selected", other: "\(4) faces selected"), "4 faces selected")
        XCTAssertEqual(LCount(0, one: "\(0) face selected", other: "\(0) faces selected"), "0 faces selected")
    }

    func testAMarkedNameStaysEnglish() {
        XCTAssertEqual(LMark("Brushed Steel"), "Brushed Steel")
        XCTAssertEqual(LKey("A name nobody translated"), "A name nobody translated")
    }

    // MARK: - Filling a translated sentence

    func testFillTakesValuesInOrder() {
        XCTAssertEqual(Localization.fill("%@ von %@", ["2", "5"]), "2 von 5")
    }

    func testFillFollowsATranslationThatMovesTheValues() {
        XCTAssertEqual(Localization.fill("%2$@ 中的 %1$@", ["第 2 个", "5 个"]), "5 个 中的 第 2 个")
        XCTAssertEqual(Localization.fill("%2$@%1$@%2$@", ["a", "b"]), "bab")
    }

    func testFillToleratesADroppedOrMissingValue() {
        XCTAssertEqual(Localization.fill("%1$@ Teile", ["3", "s"]), "3 Teile")
        XCTAssertEqual(Localization.fill("%@ und %@", ["eins"]), "eins und ")
        XCTAssertEqual(Localization.fill("%3$@!", ["a"]), "!")
    }

    func testFillLeavesOtherPercentSequencesAlone() {
        XCTAssertEqual(Localization.fill("50%% von %@", ["x"]), "50% von x")
        XCTAssertEqual(Localization.fill("100%", []), "100%")
        XCTAssertEqual(Localization.fill("%d and %5", ["x"]), "%d and %5")
        XCTAssertEqual(Localization.fill("kein Platzhalter", ["x"]), "kein Platzhalter")
    }

    // MARK: - The catalog

    func testTheAppCarriesEveryLanguage() {
        let shipped = Set(Bundle.main.localizations)
        for language in Localization.languages {
            XCTAssertTrue(shipped.contains(language), "\(language) is missing from the app bundle")
        }
    }

    /// A name that reaches the screen through `LKey` (an enum's raw value, a
    /// preset's name) is only translated if somebody listed it.
    func testEveryNameShownThroughLKeyIsInTheCatalog() {
        var names = Localization.rawValueNames
        names += BooleanOverride.allCases.map(\.rawValue)
        names += [BooleanKind.union, .subtract, .intersect].flatMap { [$0.rawValue, $0.rawValue.capitalized] }
        names += EditorViewModel.PatternState.Kind.allCases.map(\.rawValue)
        names += EditorViewModel.VisualizationTab.allCases.map(\.rawValue)
        names += MaterialPreset.Category.allCases.map(\.rawValue)
        names += MaterialPreset.library.map(\.name)
        names += EnvironmentPreset.library.map(\.name)
        names += CreateTool.allCases.map(\.rawValue.capitalized)
        // A command category is its own meaning of the word ("Project", "Edit").
        let categories = Set(AppCommand.Category.allCases.map(\.rawValue.capitalized))
        for name in Set(names).subtracting(categories).sorted() {
            XCTAssertTrue(Localization.isKnown(name), "“\(name)” is shown through LKey but is not in Localizable.xcstrings")
        }
        for name in categories.sorted() {
            XCTAssertTrue(Localization.isKnown(name + " [category]"), "the category “\(name)” is not in Localizable.xcstrings")
        }
    }

    /// The catalog's keys are read from the source by a script; these are the
    /// shapes it could get wrong (a multi-line literal, a second meaning, a
    /// sentence joined with +, a printf format).
    func testKeysTheScriptCouldMisreadAreInTheCatalog() {
        for key in [
            "This project was saved by a newer version of the app. It opens read-only here — changes will not be saved. Update the app to edit it.",
            "%@ item(s) in this project couldn't be read by this version of the app. They stay safely stored and are hidden from the editor; nothing has been deleted.",
            "Back [navigation]",
            "Project [category]",
            "Within %.2f mm",
            "%@ faces selected",
        ] {
            XCTAssertTrue(Localization.isKnown(key), "not in the catalog: \(key)")
        }
    }

    func testASecondMeaningFallsBackToThePlainEnglish() {
        XCTAssertEqual(L("Back", context: "navigation"), "Back")
        XCTAssertEqual(L("No such sentence anywhere", context: "nowhere"), "No such sentence anywhere")
        XCTAssertEqual(LKey("Project", context: "category"), "Project")
    }

    func testDrawingTextStaysEnglishAndNamesKeepTheirCase() {
        XCTAssertEqual(Localization.inEnglish { L("Front") }, "Front")
        XCTAssertFalse(Localization.writingEnglish)
        XCTAssertEqual(Localization.midSentence("Fillet"), "fillet")
    }

    /// Every language's table answers for a command title, a sentence with a
    /// value and a material name, and keeps the value's placeholder.
    func testEachLanguageTranslatesASample() throws {
        for language in Localization.languages where language != "en" {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), language)
            let bundle = try XCTUnwrap(Bundle(path: path))
            for key in ["Extrude", "Tap a body to shell", "Steel", "%@ faces selected"] {
                let value = bundle.localizedString(forKey: key, value: "\u{1}", table: nil)
                XCTAssertNotEqual(value, "\u{1}", "\(language) has no entry for “\(key)”")
                XCTAssertFalse(value.isEmpty, "\(language): “\(key)” is empty")
            }
            let sentence = bundle.localizedString(forKey: "%@ faces selected", value: nil, table: nil)
            XCTAssertTrue(sentence.contains("%@") || sentence.contains("%1$@"), "\(language) lost the count: \(sentence)")
            XCTAssertNotEqual(bundle.localizedString(forKey: "Tap a body to shell", value: nil, table: nil),
                              "Tap a body to shell", "\(language) still shows English")
        }
    }
}
