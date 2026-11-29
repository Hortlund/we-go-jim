import XCTest

final class CloudBackupProgressUITests: XCTestCase {
    @MainActor
    func testRestoreRetryReplacesVisibleErrorAndDisablesDismissalAgain() {
        let app = launch("RETRY")
        let title = app.staticTexts["Restoring from iCloud"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Restore stopped"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["cloud-backup-progress-done"].exists)
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Restoring your data…"].exists)
        XCTAssertFalse(app.buttons["cloud-backup-progress-done"].exists)
        title.swipeDown()
        XCTAssertTrue(title.exists)
        XCTAssertTrue(app.staticTexts["Restore complete"].waitForExistence(timeout: 20))
        app.buttons["cloud-backup-progress-done"].tap()
    }

    @MainActor
    func testRestoreShowsCountsBlocksSwipeDismissalAndKeepsCompletion() {
        let app = launch("RESTORE")
        let title = app.staticTexts["Restoring from iCloud"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["50 of 200 backup parts"].exists)
        XCTAssertTrue(app.staticTexts["Please keep WGJ open until this finishes. Large backups can take a few minutes."].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Restore progress"
        attachment.lifetime = .keepAlways
        add(attachment)
        title.swipeDown()
        XCTAssertTrue(title.exists)
        XCTAssertFalse(app.buttons["cloud-backup-progress-done"].exists)
        XCTAssertTrue(app.staticTexts["Restore complete"].waitForExistence(timeout: 20))
        let done = app.buttons["cloud-backup-progress-done"]
        let sheet = app.descendants(matching: .any)["cloud-backup-progress-sheet"].firstMatch
        XCTAssertTrue(sheet.exists)
        XCTAssertGreaterThan(done.frame.width, sheet.frame.width * 0.75)
        let completion = XCTAttachment(screenshot: app.screenshot())
        completion.name = "Restore complete polished"
        completion.lifetime = .keepAlways
        add(completion)
        done.tap()
        XCTAssertFalse(app.staticTexts["Restore complete"].waitForExistence(timeout: 1))
    }

    @MainActor
    func testRestoreFailureStopsActivityAndCanBeDismissed() {
        let app = launch("FAILURE")
        XCTAssertTrue(app.staticTexts["Restoring from iCloud"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Restore stopped"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["The connection was interrupted. Check your connection and try again."].exists)
        XCTAssertFalse(app.progressIndicators.firstMatch.exists)
        app.buttons["cloud-backup-progress-done"].tap()
    }

    @MainActor
    func testAutomaticBackupStaysInBanner() {
        let app = launch("AUTOMATIC")
        XCTAssertTrue(app.staticTexts["Backing up to iCloud"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.otherElements["cloud-backup-status-banner"].exists)
        XCTAssertFalse(app.staticTexts["Please keep WGJ open until this finishes. Large backups can take a few minutes."].exists)
        let progress = app.buttons["Progress"].firstMatch
        XCTAssertTrue(progress.isHittable)
        progress.tap()
        XCTAssertTrue(app.buttons["training-journey-entry"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Automatic backup banner"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testBackupReviewBannerShowsBothCopiesAndConfirmsRestoreSeparately() {
        let app = launch("REVIEW")
        let banner = app.buttons["cloud-backup-review-banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 8))
        banner.tap()

        let backup = app.buttons["cloud-backup-review-device"]
        XCTAssertTrue(backup.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["This iPhone"].exists)
        XCTAssertTrue(app.staticTexts["iCloud"].exists)
        XCTAssertTrue(app.staticTexts["cloud-backup-review-date"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Backup review on a transferred iPhone"
        attachment.lifetime = .keepAlways
        add(attachment)

        backup.tap()
        let backupConfirmation = app.alerts["Back up this iPhone?"]
        XCTAssertTrue(backupConfirmation.waitForExistence(timeout: 3))
        XCTAssertTrue(backupConfirmation.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "becomes the previous backup")).firstMatch.exists)
        backupConfirmation.buttons["Cancel"].tap()

        app.buttons["cloud-backup-review-restore"].tap()
        let restoreConfirmation = app.alerts["Replace the data on this iPhone?"]
        XCTAssertTrue(restoreConfirmation.waitForExistence(timeout: 3))
        XCTAssertTrue(restoreConfirmation.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "will be removed")).firstMatch.exists)
        restoreConfirmation.buttons["Cancel"].tap()
        app.buttons["cloud-backup-review-later"].tap()
        XCTAssertFalse(backup.waitForExistence(timeout: 1))
    }

    @MainActor
    func testWorkoutRecapOpensBackupReviewAfterItDismisses() {
        let app = launch("REVIEW_WORKOUT")
        let review = app.buttons["workout-completion-review-backup"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Workout saved on this iPhone"].exists)
        review.tap()
        let backup = app.buttons["cloud-backup-review-device"]
        XCTAssertTrue(backup.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["workout-completion-confirm-button"].exists)

        backup.tap()
        let confirmation = app.alerts["Back up this iPhone?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        confirmation.buttons["Back Up This iPhone"].tap()
        let done = app.buttons["cloud-backup-progress-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Backup complete"].exists)
        done.tap()
    }

    @MainActor
    func testAccountSwitchDismissesRestoreConfirmationAndRefreshesTheReview() {
        let app = launch("REVIEW_ACCOUNT_CHANGE")
        let banner = app.buttons["cloud-backup-review-banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 8))
        banner.tap()

        let restore = app.buttons["cloud-backup-review-restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["iCloud, 1"].exists)
        restore.tap()
        let confirmation = app.alerts["Replace the data on this iPhone?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["iCloud, 3"].waitForExistence(timeout: 8))
        XCTAssertFalse(confirmation.exists)

        restore.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        confirmation.buttons["Cancel"].tap()
    }

    @MainActor
    private func launch(_ scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["UITEST_SKIP_SPLASH", "UITEST_IN_MEMORY_STORE", "UITEST_RESET_ACTIVE_WORKOUT_SNAPSHOT", "UITEST_BACKUP_PROGRESS_\(scenario)"]
        app.launch()
        let continueLocally = app.buttons["Continue Locally"].firstMatch
        XCTAssertTrue(continueLocally.waitForExistence(timeout: 8))
        continueLocally.tap()
        return app
    }
}
