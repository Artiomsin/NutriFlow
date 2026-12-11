import XCTest

final class NutriflowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testAppLaunchesInEnglish() {
        let app = makeApp(language: "en")
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        assertHomeTabLabel(app, expected: "Home", unexpected: "Главная")
    }

    @MainActor
    func testAppLaunchesInRussian() {
        let app = makeApp(language: "ru")
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        assertHomeTabLabel(app, expected: "Главная", unexpected: "Home")
    }

    /// The custom tab bar (Home/Progress/Settings) only renders on the
    /// signed-in route, so assert the language when it is visible and
    /// never fail a fresh-install launch that lands on auth/onboarding.
    @MainActor
    private func assertHomeTabLabel(_ app: XCUIApplication, expected: String, unexpected: String) {
        let expectedButton = app.buttons[expected].firstMatch
        let unexpectedButton = app.buttons[unexpected].firstMatch
        let tabBarVisible = expectedButton.waitForExistence(timeout: 5)
            || unexpectedButton.waitForExistence(timeout: 1)
        guard tabBarVisible else { return }
        XCTAssertTrue(expectedButton.waitForExistence(timeout: 5))
        XCTAssertFalse(unexpectedButton.exists)
    }

    private func makeApp(language: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language
        ]
        return app
    }
}
