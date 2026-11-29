import UIKit
import XCTest

final class AdaptiveLayoutUITests: XCTestCase {
    @MainActor
    func testSupersetGuidesMatchingRoundsAndRestsAfterBothExercises() {
        verifySupersetFlow(includesWarmups: false)
    }

    @MainActor
    func testSupersetWarmupsMoveToPartnerBeforeResting() {
        verifySupersetFlow(includesWarmups: true)
    }

    @MainActor
    private func verifySupersetFlow(includesWarmups: Bool) {
        var arguments = ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_SUPERSET", "UITEST_SUPERSET_SHORT_REST"]
        if includesWarmups { arguments.append("UITEST_SUPERSET_WARMUPS") }
        let app = launchLocalApp(additionalArguments: arguments)
        tapDropsetElement(app.buttons["start-workout-template-start-button-review-fixture"], in: app)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Rest after A2")).firstMatch.exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Superset")).count, 1)
        app.buttons["template-preview-start-button"].tap()
        tapDropsetElement(app.buttons["workout-superset-go-to-next-set"], in: app)

        func row(_ exercise: String, _ index: Int) -> XCUIElement {
            app.otherElements["active-workout-exercise-\(exercise)-set-\(index)"].firstMatch
        }
        func complete(_ exercise: String, _ index: Int, scroll: Bool) {
            let card = row(exercise, index)
            let weight = card.textFields["workout-set-\(index)-weight-field"]
            if scroll {
                tapDropsetElement(weight, in: app)
            } else {
                XCTAssertTrue(weight.waitForExistence(timeout: 4))
                XCTAssertTrue(weight.isHittable, "Automatically show the next exercise's matching set")
                XCTAssertGreaterThan(weight.frame.minY, 90)
                XCTAssertLessThan(weight.frame.maxY, app.frame.maxY - 100)
                weight.tap()
            }
            weight.typeText("40")
            let reps = card.textFields["workout-set-\(index)-reps-field"]
            tapDropsetElement(reps, in: app)
            reps.typeText("8")
            tapDropsetElement(card.buttons["workout-set-\(index)-completion-button"], in: app)
        }
        func assertCue(_ text: String) {
            let exerciseName = text.contains("A1") ? "Bench Press" : "Dumbbell Row"
            let cue = app.staticTexts.matching(identifier: "workout-superset-next-set-cue")
                .matching(NSPredicate(format: "label == %@", "\(text) · \(exerciseName)")).firstMatch
            XCTAssertTrue(cue.waitForExistence(timeout: 4), app.debugDescription)
            XCTAssertFalse(app.staticTexts["workout-superset-follow-up-cue"].exists)
        }
        let restTimer = app.descendants(matching: .any).matching(identifier: "active-workout-rest-timer").firstMatch
        if includesWarmups {
            complete("ui-test-bench", 0, scroll: false)
            assertCue("Do now: A2 · Warmup Set")
            XCTAssertFalse(restTimer.exists, "A1 warmup moves straight to A2 warmup")
            let warmupScreenshot = XCTAttachment(screenshot: app.screenshot())
            warmupScreenshot.name = "A2 warmup guidance without premature rest"
            warmupScreenshot.lifetime = .keepAlways
            add(warmupScreenshot)
            complete("ui-test-row", 0, scroll: false)
            XCTAssertTrue(restTimer.waitForExistence(timeout: 4), "Rest only after both warmups")
            assertCue("After rest: A1 · Working Set 1")
            app.buttons["active-workout-dismiss-rest-button"].tap()
            XCTAssertTrue(restTimer.waitForNonExistence(timeout: 4))
        }
        let firstWorkingIndex = includesWarmups ? 1 : 0
        complete("ui-test-bench", firstWorkingIndex, scroll: false)
        assertCue("Do now: A2 · Working Set 1")
        XCTAssertFalse(restTimer.exists, "No rest between A1 and A2")
        complete("ui-test-row", firstWorkingIndex, scroll: false)
        assertCue("After rest: A1 · Working Set 2")
        XCTAssertTrue(restTimer.waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Bench Press · Next: A1 · Working Set 2")).firstMatch.exists, app.debugDescription)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Superset round rest and next set guidance"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(restTimer.waitForNonExistence(timeout: 20), "The round rest should finish naturally")
        assertCue("Do now: A1 · Working Set 2")

        // The destination and logged round survive minimizing and reopening the workout.
        app.buttons["active-workout-minimize-button"].tap()
        let resume = app.buttons["active-workout-strip"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        resume.tap()
        assertCue("Do now: A1 · Working Set 2")
        complete("ui-test-bench", firstWorkingIndex + 1, scroll: false)
        assertCue("Do now: A2 · Working Set 2")
        XCTAssertFalse(restTimer.exists)
        complete("ui-test-row", firstWorkingIndex + 1, scroll: false)
        XCTAssertTrue(restTimer.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Superset complete")).firstMatch.exists)
        func assertBothClosed() {
            for exercise in ["ui-test-bench", "ui-test-row"] {
                let expand = app.buttons["active-workout-exercise-\(exercise)-expand-button"]
                let closed = NSPredicate(format: "value == %@", "Collapsed")
                XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: closed, object: expand)], timeout: 4) == .completed,
                              "Close both completed superset exercises when auto-close is enabled: \(exercise)")
            }
        }
        assertBothClosed()
        let completedScreenshot = XCTAttachment(screenshot: app.screenshot())
        completedScreenshot.name = "Both completed superset exercises closed"
        completedScreenshot.lifetime = .keepAlways
        add(completedScreenshot)
        app.buttons["active-workout-dismiss-rest-button"].tap()
        XCTAssertTrue(restTimer.waitForNonExistence(timeout: 4))
        app.buttons["active-workout-minimize-button"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        resume.tap()
        assertBothClosed()
    }

    @MainActor
    func testTemplateDropsStayIndependentAndCarryIntoCompactWorkoutRows() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW"])
        let edit = app.buttons["start-workout-template-inline-edit-button-review-fixture"]
        tapDropsetElement(edit, in: app)
        let expand = app.buttons["template-editor-exercise-ui-test-bench-expand-button"]
        tapDropsetElement(expand, in: app)
        tapDropsetElement(app.buttons["Add Set"].firstMatch, in: app)

        let addFirst = app.buttons["template-set-0-add-drop-stage-button"]
        let addSecond = app.buttons["template-set-1-add-drop-stage-button"]
        tapDropsetElement(addFirst, in: app)
        tapDropsetElement(addSecond, in: app)
        let weight = app.textFields["template-set-0-drop-stage-0-weight-field"]
        tapDropsetElement(weight, in: app)
        typeTemplateDropText("040", into: weight, in: app)
        XCTAssertEqual(weight.value as? String, "040", "Keep in-progress input while focused")
        let reps = app.textFields["template-set-0-drop-stage-0-reps-field"]
        tapDropsetElement(reps, in: app)
        XCTAssertEqual(weight.value as? String, "40", "Normalize when switching drop fields")
        typeTemplateDropText("008", into: reps, in: app)
        XCTAssertEqual(reps.value as? String, "008", "Keep in-progress input while focused")
        if UIDevice.current.userInterfaceIdiom == .pad {
            typeTemplateDropText(".5", into: reps, in: app)
            XCTAssertEqual(reps.value as? String, "008.5", "Keep the invalid edit available for correction")
        }
        tapDropsetElement(weight, in: app)
        XCTAssertEqual(reps.value as? String, "8", "Restore the last valid count when leaving the reps field")
        let hideKeyboard = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hideKeyboard.exists && hideKeyboard.isHittable { hideKeyboard.tap() }

        // Editing an otherwise unchanged sibling must preserve the first set's drafts.
        let siblingWeight = app.textFields["template-set-1-drop-stage-0-weight-field"]
        tapDropsetElement(siblingWeight, in: app)
        typeTemplateDropText("025", into: siblingWeight, in: app)
        let siblingReps = app.textFields["template-set-1-drop-stage-0-reps-field"]
        tapDropsetElement(siblingReps, in: app)
        XCTAssertEqual(siblingWeight.value as? String, "25")
        typeTemplateDropText("006", into: siblingReps, in: app)
        XCTAssertEqual(siblingReps.value as? String, "006")
        tapDropsetElement(addFirst, in: app, requiresSoftwareKeyboard: UIDevice.current.userInterfaceIdiom == .pad)
        XCTAssertTrue(app.textFields["template-set-0-drop-stage-1-weight-field"].waitForExistence(timeout: 4))
        XCTAssertEqual(weight.value as? String, "40")
        XCTAssertEqual(reps.value as? String, "8")
        XCTAssertTrue(app.textFields["template-set-1-drop-stage-0-weight-field"].exists)
        XCTAssertFalse(app.textFields["template-editor-name-field"].isHittable,
            "Adding a drop should preserve the editor's scroll position")
        let templateScreenshot = XCTAttachment(screenshot: app.screenshot())
        templateScreenshot.name = "Compact template dropset with options"
        templateScreenshot.lifetime = .keepAlways
        add(templateScreenshot)

        XCTAssertFalse(app.buttons["template-set-0-drop-stage-0-delete-button"].exists,
            "Deleting a drop requires opening its options")
        tapDropsetElement(app.buttons["template-set-0-drop-stage-0-options-button"], in: app)
        app.buttons["template-set-0-drop-stage-0-delete-button"].firstMatch.tap()
        XCTAssertTrue(app.textFields["template-set-0-drop-stage-0-weight-field"].exists)
        XCTAssertTrue(app.textFields["template-set-0-drop-stage-1-weight-field"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.textFields["template-set-1-drop-stage-0-weight-field"].exists)
        tapDropsetElement(app.buttons["template-set-0-drop-stage-0-options-button"], in: app)
        app.buttons["template-set-0-drop-stage-0-delete-button"].firstMatch.tap()
        XCTAssertTrue(app.textFields["template-set-0-drop-stage-0-weight-field"].waitForNonExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(app.textFields["template-set-1-drop-stage-0-weight-field"].exists)
        tapDropsetElement(addFirst, in: app)
        app.buttons["template-editor-save-button"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 8))

        // Verify the saved collection, rather than only the editor's local presentation.
        tapDropsetElement(edit, in: app)
        tapDropsetElement(expand, in: app)
        XCTAssertTrue(app.textFields["template-set-0-drop-stage-0-weight-field"].exists)
        XCTAssertTrue(app.textFields["template-set-1-drop-stage-0-weight-field"].exists)
        XCTAssertEqual(siblingWeight.value as? String, "25")
        XCTAssertEqual(siblingReps.value as? String, "6")
        app.buttons["Cancel"].tap()
        tapDropsetElement(app.buttons["start-workout-template-start-button-review-fixture"], in: app)
        app.buttons["template-preview-start-button"].tap()
        tapDropsetElement(app.buttons["active-workout-exercise-ui-test-bench-expand-button"], in: app)
        let elapsedTimer = app.descendants(matching: .any)
            .matching(identifier: "active-workout-elapsed-timer").firstMatch
        XCTAssertTrue(elapsedTimer.waitForExistence(timeout: 4),
            "Confirm the timer query finds the idle dock before testing focus")
        let workoutWeight = app.textFields["workout-set-0-drop-stage-0-weight-field"]
        tapDropsetElement(workoutWeight, in: app)
        workoutWeight.typeText("35")
        XCTAssertTrue(elapsedTimer.waitForNonExistence(timeout: 4),
            "The timer dock must stay hidden while the drop weight field is focused")
        let workoutReps = app.textFields["workout-set-0-drop-stage-0-reps-field"]
        tapDropsetElement(workoutReps, in: app)
        workoutReps.typeText("6")
        let completion = app.buttons["workout-set-0-drop-stage-0-completion-button"]
        XCTAssertEqual(workoutWeight.frame.midY, workoutReps.frame.midY, accuracy: 3)
        XCTAssertEqual(workoutReps.frame.midY, completion.frame.midY, accuracy: 3)
        XCTAssertFalse(completion.isEnabled, "Complete the parent set before its drops")
        XCTAssertEqual(workoutWeight.value as? String, "35 kilograms")
        XCTAssertEqual(workoutReps.value as? String, "6 reps")
        XCTAssertTrue(elapsedTimer.waitForNonExistence(timeout: 4),
            "The timer dock must stay hidden while a drop field is focused")

        let mainWeight = app.textFields["workout-set-0-weight-field"]
        tapDropsetElement(mainWeight, in: app)
        mainWeight.typeText("50")
        let mainReps = app.textFields["workout-set-0-reps-field"]
        tapDropsetElement(mainReps, in: app)
        mainReps.typeText("8")
        let mainCompletion = app.buttons["workout-set-0-completion-button"]
        tapDropsetElement(mainCompletion, in: app)
        XCTAssertTrue(elapsedTimer.waitForExistence(timeout: 4),
            "The timer dock must return after completing the main set dismisses input focus")
        XCTAssertTrue(completion.isEnabled)
        tapDropsetElement(completion, in: app)
        XCTAssertEqual(completion.label, "Undo drop 1")
        XCTAssertEqual(app.buttons["workout-set-1-drop-stage-0-completion-button"].label, "Complete drop 1")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Compact per-set drops in active workout"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        tapDropsetElement(mainCompletion, in: app)
        XCTAssertEqual(completion.label, "Complete drop 1")
        XCTAssertFalse(completion.isEnabled)
        XCTAssertFalse(app.buttons["workout-set-0-drop-stage-0-delete-button"].exists)
        let dropOptions = app.buttons["workout-set-0-drop-stage-0-options-button"]
        tapDropsetElement(dropOptions, in: app)
        XCTAssertTrue(app.buttons["workout-set-0-drop-stage-0-delete-button"].firstMatch.waitForExistence(timeout: 3))
        // iOS 26 presents these actions in a popover that closes on an outside tap.
        // Other dialog presentations provide the standard Cancel button.
        if app.buttons["Cancel"].firstMatch.exists {
            app.buttons["Cancel"].firstMatch.tap()
        } else {
            app.otherElements["PopoverDismissRegion"].firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.25)).tap()
        }
        XCTAssertTrue(app.buttons["workout-set-0-drop-stage-0-delete-button"].firstMatch.waitForNonExistence(timeout: 3))
        XCTAssertTrue(workoutWeight.exists, "Opening or cancelling options must preserve the drop")
        tapDropsetElement(dropOptions, in: app)
        app.buttons["workout-set-0-drop-stage-0-delete-button"].firstMatch.tap()
        XCTAssertTrue(workoutWeight.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.textFields["workout-set-1-drop-stage-0-weight-field"].exists)
    }

    @MainActor
    func testWorkoutDropsStackAtAccessibilityTextSize() {
        let app = launchLocalApp(additionalArguments: [
            "UITEST_SEED_TEMPLATE_REVIEW",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        tapDropsetElement(app.buttons["start-workout-template-start-button-review-fixture"], in: app)
        let start = app.buttons["template-preview-start-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        tapDropsetElement(app.buttons["active-workout-exercise-ui-test-bench-expand-button"], in: app)
        tapDropsetElement(app.buttons["workout-set-actions-button-0"], in: app)
        app.buttons["Make dropset"].firstMatch.tap()
        let weight = app.textFields["workout-set-0-drop-stage-0-weight-field"]
        XCTAssertTrue(weight.waitForExistence(timeout: 8))
        let reps = app.textFields["workout-set-0-drop-stage-0-reps-field"]
        XCTAssertTrue(reps.exists)
        XCTAssertLessThan(weight.frame.maxY, reps.frame.minY)
        XCTAssertGreaterThan(weight.frame.width, 100)
        XCTAssertGreaterThan(reps.frame.width, 100)
    }

    @MainActor
    func testLargeTextWorkoutStripAndFinishConfirmationStayReachable() {
        let app = launchLocalApp(additionalArguments: [
            "UITEST_SEED_TEMPLATE_REVIEW", "UITEST_TEMPLATE_PREVIOUS_MULTIPLE",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        tapDropsetElement(app.buttons["start-workout-template-start-button-review-fixture"], in: app)
        let start = app.buttons["template-preview-start-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        tapDropsetElement(app.buttons["active-workout-exercise-ui-test-bench-expand-button"], in: app)

        let weight = app.textFields["workout-set-1-weight-field"]
        tapDropsetElement(weight, in: app)
        weight.typeText("50")
        let reps = app.textFields["workout-set-1-reps-field"]
        tapDropsetElement(reps, in: app)
        reps.typeText("8")
        tapDropsetElement(app.buttons["workout-set-1-completion-button"], in: app)
        XCTAssertTrue(app.descendants(matching: .any)["active-workout-rest-timer"].firstMatch.waitForExistence(timeout: 4))

        app.buttons["active-workout-minimize-button"].tap()
        let strip = app.buttons["active-workout-strip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 4))
        XCTAssertTrue(strip.isHittable)
        XCTAssertLessThan(strip.frame.height, app.frame.height / 3)
        XCTAssertTrue(strip.label.contains("Bench Press"))
        strip.tap()

        let finish = app.buttons["active-workout-finish-button"]
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        finish.tap()
        let confirmation = app.scrollViews["active-workout-finish-confirmation-sheet"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 4))
        let confirm = confirmation.buttons["Finish Anyway"]
        for _ in 0..<4 where !confirm.isHittable { confirmation.swipeUp() }
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(app.otherElements["workout-completion-summary"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func typeTemplateDropText(_ text: String, into field: XCUIElement, in app: XCUIApplication) {
        for character in text {
            let key = app.keyboards.keys[String(character)].firstMatch
            if key.isHittable {
                key.tap()
            } else if key.exists && app.frame.contains(key.frame), !key.frame.isEmpty {
                key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            } else {
                field.typeText(String(character))
            }
        }
    }

    @MainActor
    private func tapDropsetElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        requiresSoftwareKeyboard: Bool = false
    ) {
        _ = element.waitForExistence(timeout: 2)
        let templateScroll = app.scrollViews["template-editor-scroll-view"].firstMatch
        let workoutScroll = app.scrollViews["active-workout-scroll-view"].firstMatch
        let homeScroll = app.scrollViews["start-workout-scroll-view"].firstMatch
        let keyboard = app.keyboards.firstMatch
        for _ in 0..<12 {
            let scroll = [templateScroll, workoutScroll, homeScroll].first(where: \.exists) ?? app
            let viewport = scroll.frame
            let visibleTop = max(app.frame.minY + 96, viewport.minY + 84)
            let keyboardFrame = keyboard.exists ? keyboard.frame.intersection(app.frame) : .null
            var visibleBottom = min(app.frame.maxY - 110, viewport.maxY - 65)
            if !keyboardFrame.isNull, keyboardFrame.height > 40 {
                visibleBottom = min(visibleBottom, keyboardFrame.minY - 55)
            }
            let timerTitle = app.staticTexts.matching(NSPredicate(
                format: "label BEGINSWITH[c] %@ OR label BEGINSWITH[c] %@",
                "Elapsed time", "Rest timer"
            )).firstMatch
            if scroll == workoutScroll, timerTitle.exists && timerTitle.frame.minY > visibleTop {
                visibleBottom = min(visibleBottom, timerTitle.frame.minY - 16)
            }
            let target = element.exists ? element.frame : .null
            if element.isHittable && target.midY > visibleTop && target.midY < visibleBottom {
                if requiresSoftwareKeyboard {
                    XCTAssertGreaterThan(keyboardFrame.height, 40,
                        "Keep the software keyboard visible while adding another drop")
                }
                element.tap()
                return
            }
            let travel = visibleBottom - visibleTop
            guard travel > 40 else { break }
            let distance = target.isNull ? travel : min(travel, max(60, abs(target.midY - (visibleTop + travel / 2))))
            let towardStart = !target.isNull && target.midY < visibleTop
            let startY = towardStart ? visibleTop : visibleBottom
            let endY = towardStart ? startY + distance : startY - distance
            let x = keyboardFrame.isNull ? 0.3 : min(42 / viewport.width, 0.12)
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: x, dy: (startY - viewport.minY) / viewport.height))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: x, dy: (endY - viewport.minY) / viewport.height))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 400, thenHoldForDuration: 0.15)
        }
        XCTAssertTrue(element.exists, element.debugDescription)
        XCTAssertTrue(element.isHittable, app.debugDescription)
        if requiresSoftwareKeyboard {
            XCTAssertGreaterThan(keyboard.frame.intersection(app.frame).height, 40,
                "Keep the software keyboard visible while adding another drop")
        }
        element.tap()
    }

    @MainActor
    func testTemplateCardioPlanningOnlyOffersWarmupAndFinisher() {
        let app = launchLocalApp()
        let newTemplate = app.buttons["start-workout-new-template-button"]
        XCTAssertTrue(newTemplate.waitForExistence(timeout: 8))
        newTemplate.tap()
        let warmup = app.buttons["template-editor-warmUp-add-button"]
        XCTAssertTrue(warmup.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["template-editor-main-add-button"].exists)
        XCTAssertFalse(app.staticTexts["Main Cardio"].exists)
        let name = app.textFields["template-editor-name-field"]
        name.tap()
        name.typeText("Strength Plan")
        warmup.tap()
        let walk = app.buttons["cardio-quick-choice-seed-outdoor-walk"]
        XCTAssertTrue(walk.waitForExistence(timeout: 8))
        walk.tap()
        let roles = app.segmentedControls["cardio-setup-role-picker"]
        XCTAssertTrue(roles.waitForExistence(timeout: 8))
        XCTAssertEqual(roles.buttons.count, 2)
        XCTAssertTrue(roles.buttons["Warm-up"].exists)
        XCTAssertTrue(roles.buttons["Finisher"].exists)
        XCTAssertFalse(roles.buttons["Main"].exists)
        roles.buttons["Finisher"].tap()
        app.buttons["cardio-setup-save-button"].tap()
        XCTAssertTrue(warmup.waitForExistence(timeout: 8))
        let finisher = app.buttons["template-editor-finisher-add-button"]
        for _ in 0..<3 where !finisher.isHittable { app.swipeUp() }
        XCTAssertTrue(finisher.isHittable)
        XCTAssertFalse(app.staticTexts["Main Cardio"].exists)
        app.buttons["template-editor-save-button"].tap()
        XCTAssertTrue(app.staticTexts["Strength Plan"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor
    func testYearInTrainingRecapPreviewsAndSharesAnImage() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS", "UITEST_SEED_HISTORY_CARDIO_ROUTE", "UITEST_PROGRESS_PRIOR_YEAR"])
        openTrainingJourneyFromProgress(in: app)
        let recap = app.buttons["training-year-recap-entry"]
        let journeyScroll = app.scrollViews["training-journey-screen"]
        for _ in 0..<3 where !recap.isHittable { scrollVertically(journeyScroll) }
        XCTAssertTrue(recap.isHittable)
        recap.tap()
        XCTAssertTrue(app.images["training-year-recap-image"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["training-year-recap-picker"].exists, app.debugDescription)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "My Year in Training preview"
        attachment.lifetime = .keepAlways
        add(attachment)
        let previousDate = Calendar.current.date(byAdding: .year, value: -1, to: Date())!
        let previousYear = previousDate.formatted(.dateTime.year())
        app.buttons["training-year-recap-picker"].tap()
        app.buttons[previousYear].firstMatch.tap()
        let image = app.images["training-year-recap-image"]
        XCTAssertTrue(image.waitForExistence(timeout: 8))
        XCTAssertTrue(image.label.contains(previousYear))
        XCTAssertTrue(app.staticTexts["Year in training"].exists)
        let picker = app.buttons["training-year-recap-picker"]
        let pickerFrame = picker.frame
        scrollVertically(app.scrollViews.firstMatch)
        XCTAssertTrue(picker.exists)
        XCTAssertEqual(picker.frame.minY, pickerFrame.minY, accuracy: 2)
        // Menu's isHittable result is unreliable on iOS 18. Verify a real selection
        // after scrolling instead of only checking the accessibility wrapper.
        picker.tap()
        XCTAssertTrue(app.buttons[previousYear].firstMatch.waitForExistence(timeout: 4))
        app.buttons[previousYear].firstMatch.tap()
        scrollVertically(app.scrollViews.firstMatch, towardEnd: false)
        let previousYearAttachment = XCTAttachment(screenshot: app.screenshot())
        previousYearAttachment.name = "Previous year recap"
        previousYearAttachment.lifetime = .keepAlways
        add(previousYearAttachment)
        let share = app.buttons["training-year-recap-share"]
        XCTAssertTrue(share.isEnabled)
        share.tap()
        XCTAssertTrue(app.cells["Copy"].firstMatch.waitForExistence(timeout: 8))
        app.cells["Copy"].firstMatch.tap()
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["training-year-recap-entry"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testYearInTrainingRecapSupportsAccessibilityTextSize() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        openTrainingJourneyFromProgress(in: app)
        let scroll = app.scrollViews["training-journey-screen"]
        let recap = app.buttons["training-year-recap-entry"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 4))
        for _ in 0..<10 where !recap.isHittable { scrollVertically(scroll) }
        XCTAssertTrue(recap.isHittable)
        recap.tap()
        XCTAssertTrue(app.images["training-year-recap-image"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["training-year-recap-share"].isHittable)
        XCTAssertTrue(app.buttons["training-year-recap-share"].isEnabled)
        app.buttons["Close"].firstMatch.tap()
    }

    @MainActor
    func testTrainingJourneyIsOnlyAvailableFromProgress() {
        let app = launchLocalApp()
        app.buttons["Profile"].firstMatch.tap()
        XCTAssertFalse(app.buttons["training-journey-entry"].exists)
        openTrainingJourneyFromProgress(in: app)
        XCTAssertTrue(app.staticTexts["Your story starts here"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["training-year-recap-entry"].exists)
    }

    @MainActor
    func testTrainingJourneyCalendarAndMilestoneOpenSavedWorkouts() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS", "UITEST_SEED_HISTORY_CARDIO_ROUTE"])
        openTrainingJourneyFromProgress(in: app)
        XCTAssertTrue(app.staticTexts["Look how far you've come."].waitForExistence(timeout: 8))
        let fixtureDate = Calendar.current.date(byAdding: .month, value: -8, to: Date())!
        let fixtureYear = Calendar.current.component(.year, from: fixtureDate)
        if fixtureYear != Calendar.current.component(.year, from: Date()) {
            app.buttons["journey-year-picker"].tap()
            app.buttons[fixtureYear.formatted(.number.grouping(.never))].tap()
        }
        let fixtureMonth = Calendar.current.component(.month, from: fixtureDate)
        let month = app.buttons["journey-month-\(fixtureMonth)"]
        let scroll = app.scrollViews["training-journey-screen"]
        for _ in 0..<8 where !month.isHittable { scrollVertically(scroll) }
        XCTAssertTrue(month.isHittable)
        month.tap()
        let workout = app.buttons.containing(.staticText, identifier: "Progress Fixture 1").firstMatch
        XCTAssertTrue(workout.waitForExistence(timeout: 8))
        workout.tap()
        XCTAssertTrue(app.navigationBars["Workout"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Close"].firstMatch.tap()

        let strength = app.buttons["journey-milestone-strength"].firstMatch
        for _ in 0..<14 where !strength.isHittable { scrollVertically(scroll) }
        XCTAssertTrue(strength.isHittable)
        strength.tap()
        XCTAssertTrue(app.navigationBars["Workout"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testJourneyIndividualPRPreviewsAndSharesWithoutWorkout() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS"])
        openTrainingJourneyFromProgress(in: app)
        let share = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "share-pr-")).firstMatch
        let scroll = app.scrollViews["training-journey-screen"]
        for _ in 0..<16 where !share.isHittable { scrollVertically(scroll) }
        XCTAssertTrue(share.isHittable, app.debugDescription)
        share.tap()
        XCTAssertTrue(app.navigationBars["Personal Record"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["TOTAL VOLUME"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Individual PR preview"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["personal-record-share-export"].tap()
        let copy = app.cells["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 8))
        copy.tap()
        XCTAssertTrue(app.buttons["personal-record-share-export"].waitForExistence(timeout: 8))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Your Journey"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testJourneyMilestoneSharingAndHighlightReel() {
        verifyJourneyMilestoneSharingAndHighlightReel()
    }

    @MainActor
    func testJourneyCelebrationsSupportAccessibilityTextSize() {
        verifyJourneyMilestoneSharingAndHighlightReel(additionalArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    @MainActor
    private func verifyJourneyMilestoneSharingAndHighlightReel(additionalArguments: [String] = []) {
        let textSize = additionalArguments.isEmpty
            ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"] : additionalArguments
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS"] + textSize)
        openTrainingJourneyFromProgress(in: app)
        let journeyScroll = app.scrollViews["training-journey-screen"]
        let next = app.staticTexts["Next up"]
        for _ in 0..<18 where !next.isHittable { scrollVertically(journeyScroll) }
        XCTAssertTrue(next.isHittable)
        let allGoals = app.buttons["journey-all-goals"]
        for _ in 0..<5 where !allGoals.isHittable { scrollVertically(journeyScroll) }
        XCTAssertTrue(allGoals.isHittable)
        allGoals.tap()
        XCTAssertTrue(app.navigationBars["Achievements"].waitForExistence(timeout: 8))
        let goalFilter = app.buttons["journey-goal-filter"]
        XCTAssertTrue(goalFilter.isHittable)
        verifyScrollingFilterStaysInItsRow(goalFilter, choose: "To unlock", in: app)
        let future = app.descendants(matching: .any)["journey-goal-first-cardio"].firstMatch
        for _ in 0..<8 where !future.isHittable { scrollVertically(app.scrollViews.firstMatch) }
        XCTAssertTrue(future.isHittable, app.debugDescription)
        let goalScreenshot = XCTAttachment(screenshot: app.screenshot())
        goalScreenshot.name = "Achievement goals still to unlock"
        goalScreenshot.lifetime = .keepAlways
        add(goalScreenshot)
        let workoutSeries = app.buttons["journey-goal-series-workouts"]
        for _ in 0..<16 where !workoutSeries.isHittable { scrollVertically(app.scrollViews.firstMatch) }
        XCTAssertTrue(workoutSeries.isHittable)
        workoutSeries.tap()
        XCTAssertTrue(app.navigationBars["Showing up"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Current goal"].exists)
        let laterGoal = app.descendants(matching: .any)["journey-goal-workouts-100"].firstMatch
        for _ in 0..<10 where !laterGoal.isHittable { scrollVertically(app.scrollViews.firstMatch) }
        XCTAssertTrue(laterGoal.isHittable)
        app.navigationBars["Showing up"].buttons.element(boundBy: 0).tap()
        for _ in 0..<14 where !goalFilter.isHittable { scrollVertically(app.scrollViews.firstMatch, towardEnd: false) }
        goalFilter.tap()
        app.buttons["Cleared"].tap()
        let beginning = app.descendants(matching: .any)["journey-goal-beginning"].firstMatch
        XCTAssertTrue(beginning.waitForExistence(timeout: 5))
        selectAchievementPage("Stats", in: app)
        let streak = app.descendants(matching: .any)["journey-achievement-streak"].firstMatch
        XCTAssertTrue(streak.waitForExistence(timeout: 5))
        let yearPicker = app.buttons["journey-achievement-year"]
        yearPicker.tap()
        app.buttons[String(Calendar.current.component(.year, from: Date()))].tap()
        let moments = app.descendants(matching: .any)["journey-achievement-moments"].firstMatch
        XCTAssertTrue(moments.waitForExistence(timeout: 5))
        selectAchievementPage("Earned", in: app)
        let earnedFilter = app.buttons["journey-earned-filter"]
        for _ in 0..<3 where !earnedFilter.isHittable { scrollVertically(app.scrollViews.firstMatch, towardEnd: false) }
        verifyScrollingFilterStaysInItsRow(earnedFilter, choose: "All achievements", in: app)
        earnedFilter.tap()
        app.buttons["Milestones"].tap()
        let share = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "share-milestone-")).firstMatch
        for _ in 0..<10 where !share.isHittable { scrollVertically(app.scrollViews.firstMatch) }
        XCTAssertTrue(share.isHittable, app.debugDescription)
        share.tap()
        XCTAssertTrue(app.navigationBars["Milestone"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["achievement-meme-toggle"].exists)
        XCTAssertFalse(app.staticTexts["Share this achievement on its own."].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Milestone share with story header and raised caption"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["personal-record-share-export"].tap()
        let copy = app.cells["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 8))
        copy.tap()
        XCTAssertTrue(app.buttons["personal-record-share-export"].waitForExistence(timeout: 8))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Achievements"].waitForExistence(timeout: 8))
        app.navigationBars["Achievements"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Your Journey"].waitForExistence(timeout: 8))
        if !additionalArguments.isEmpty {
            let filter = app.buttons["journey-filter-picker"]
            for _ in 0..<12 where !filter.isHittable { scrollVertically(journeyScroll) }
            XCTAssertTrue(filter.isHittable)
            verifyScrollingFilterStaysInItsRow(filter, choose: "All", in: app)
        }
    }

    @MainActor
    private func selectAchievementPage(_ title: String, in app: XCUIApplication) {
        let picker = app.buttons["journey-achievement-page-picker"]
        if picker.exists {
            picker.tap()
            app.buttons[title].firstMatch.tap()
        } else {
            app.buttons["journey-achievement-page-\(title.lowercased())"].tap()
        }
    }

    @MainActor
    private func verifyScrollingFilterStaysInItsRow(_ button: XCUIElement, choose option: String, in app: XCUIApplication) {
        let originalFrame = button.frame
        button.tap()
        app.buttons[option].firstMatch.tap()
        XCTAssertEqual(button.frame.minY, originalFrame.minY, accuracy: 4,
            "Dismissing the options must return the source button to its row")
        let scroll = app.scrollViews.firstMatch
        scrollVertically(scroll)
        XCTAssertTrue(!button.isHittable || button.frame.maxY < originalFrame.maxY - 40,
            "The filter must scroll with its content, without a floating copy")
        let pagePicker = app.buttons["journey-achievement-page-picker"]
        for _ in 0..<6 {
            let isBelowPagePicker = !pagePicker.exists || button.frame.midY > pagePicker.frame.maxY + 8
            if button.isHittable && isBelowPagePicker { break }
            scrollVertically(scroll, towardEnd: false)
        }
        XCTAssertTrue(button.isHittable)
        if pagePicker.exists { XCTAssertGreaterThan(button.frame.midY, pagePicker.frame.maxY) }
    }

    @MainActor
    func testTrainingJourneySupportsAccessibilityTextSize() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        openTrainingJourneyFromProgress(in: app)
        XCTAssertTrue(app.staticTexts["Look how far you've come."].waitForExistence(timeout: 8))
        let scroll = app.scrollViews["training-journey-screen"]
        let month = app.buttons["journey-month-2"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 4))
        for _ in 0..<10 where !month.isHittable { scrollVertically(scroll) }
        XCTAssertTrue(month.isHittable)
        month.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testBackgroundRestNotificationAppearsNearTheTimerDeadline() {
        verifyBackgroundRestNotificationTiming(liveActivitiesEnabled: false)
    }

    @MainActor
    func testBackgroundRestNotificationAppearsNearTheDeadlineWithLiveActivity() {
        verifyBackgroundRestNotificationTiming(liveActivitiesEnabled: true)
    }

    @MainActor
    private func verifyBackgroundRestNotificationTiming(liveActivitiesEnabled: Bool) {
        let arguments = ["UITEST_ALLOW_NOTIFICATIONS"]
            + (liveActivitiesEnabled ? ["UITEST_ENABLE_LIVE_ACTIVITIES"] : [])
        let app = launchLocalApp(additionalArguments: arguments)
        app.buttons["start-workout-empty-button"].tap()
        let add = app.buttons["active-workout-empty-add-exercise-button"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let select = app.buttons["Select Barbell Bench Press"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 8))
        for _ in 0..<5 where !select.isHittable { app.scrollViews.firstMatch.swipeUp() }
        select.tap()
        let expand = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", "-expand-button")).firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        expand.tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
            "active-workout-exercise-", "-actions-button")).firstMatch.tap()
        app.buttons["Exercise Settings"].firstMatch.tap()
        let rest = app.buttons["active-workout-settings-rest-button"]
        XCTAssertTrue(rest.waitForExistence(timeout: 5))
        rest.tap()
        app.buttons["0:30"].firstMatch.tap()
        app.buttons["Save"].tap()
        let complete = app.buttons["workout-set-1-completion-button"]
        for _ in 0..<5 {
            if complete.isHittable && complete.frame.maxY < app.frame.maxY - 160 { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        app.textFields["workout-set-1-weight-field"].tap()
        app.textFields["workout-set-1-weight-field"].typeText("50")
        app.textFields["workout-set-1-reps-field"].tap()
        app.textFields["workout-set-1-reps-field"].typeText("8")
        let startedAt = Date.now
        complete.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["active-workout-rest-timer"].firstMatch.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        if liveActivitiesEnabled {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.01))
                .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.85)))
            let liveActivityAllow = springboard.buttons.matching(NSPredicate(format: "label == 'Allow' OR label == 'Always Allow'")).firstMatch
            if liveActivityAllow.waitForExistence(timeout: 2) { liveActivityAllow.tap() }
            XCTAssertTrue(springboard.staticTexts["Empty Workout"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(springboard.staticTexts["Next set"].firstMatch.exists)
            // Observe the notification banner on the Home Screen in both runs.
            XCUIDevice.shared.press(.home)
        }
        let notification = springboard.staticTexts["Rest complete"].firstMatch
        XCTAssertTrue(notification.waitForExistence(timeout: 36), springboard.debugDescription)
        let elapsed = Date.now.timeIntervalSince(startedAt)
        let measurement = XCTAttachment(string: "Background notification visible \(elapsed) seconds after starting a 30-second rest. Live Activities enabled: \(liveActivitiesEnabled).")
        measurement.lifetime = .keepAlways
        self.add(measurement)
        XCTAssertGreaterThanOrEqual(elapsed, 29)
        XCTAssertLessThan(elapsed, 34, "The rest notification appeared noticeably after the deadline.")
        let screenshot = XCTAttachment(screenshot: springboard.screenshot())
        screenshot.name = "System rest notification at its deadline"
        screenshot.lifetime = .keepAlways
        self.add(screenshot)
        app.activate()
    }

    @MainActor
    func testLiveActivitiesSettingDefaultsOffAndCanBeEnabled() {
        let app = launchLocalApp()
        app.buttons["Profile"].firstMatch.tap()
        let settings = app.buttons["profile-settings-tile"]
        for _ in 0..<12 where !settings.isHittable { app.swipeUp() }
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        let toggle = app.switches["settings-live-activities-toggle"]
        for _ in 0..<12 {
            if toggle.isHittable && toggle.frame.maxY < app.frame.maxY - 160 { break }
            app.swipeUp()
        }
        XCTAssertTrue(toggle.isHittable)
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "0")
    }

    @MainActor
    func testStrengthLiveActivityKeepsWorkoutSummaryDuringRest() {
        let app = launchLocalApp(additionalArguments: ["UITEST_ENABLE_LIVE_ACTIVITIES"])
        let start = app.buttons["start-workout-empty-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let addExercise = app.buttons["active-workout-empty-add-exercise-button"]
        XCTAssertTrue(addExercise.waitForExistence(timeout: 8))
        addExercise.tap()
        let select = app.buttons["Select Barbell Bench Press"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 8))
        for _ in 0..<5 where !select.isHittable { app.scrollViews.firstMatch.swipeUp() }
        select.tap()
        let expand = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", "-expand-button")).firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        expand.tap()
        let actions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "active-workout-exercise-", "-actions-button")).firstMatch
        actions.tap()
        app.buttons["Exercise Settings"].firstMatch.tap()
        let restMenu = app.buttons["active-workout-settings-rest-button"]
        XCTAssertTrue(restMenu.waitForExistence(timeout: 5))
        restMenu.tap()
        app.buttons["0:30"].firstMatch.tap()
        app.buttons["Save"].tap()
        let complete = app.buttons["workout-set-1-completion-button"]
        for _ in 0..<5 {
            if complete.isHittable && complete.frame.maxY < app.frame.maxY - 160 { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        let weight = app.textFields["workout-set-1-weight-field"]
        weight.tap()
        weight.typeText("50")
        let reps = app.textFields["workout-set-1-reps-field"]
        reps.tap()
        reps.typeText("8")
        complete.tap()
        XCTAssertTrue(app.descendants(matching: .any)["active-workout-rest-timer"].firstMatch.waitForExistence(timeout: 5))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.01))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.85)))
        let allow = springboard.buttons.matching(NSPredicate(format: "label == 'Allow' OR label == 'Always Allow'")).firstMatch
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        XCTAssertTrue(springboard.staticTexts["Empty Workout"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(springboard.staticTexts["1/3 sets"].firstMatch.exists)
        XCTAssertTrue(springboard.staticTexts["Next set"].firstMatch.exists)
        XCTAssertTrue(springboard.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "0:[0-9]{2}")).firstMatch.waitForExistence(timeout: 5), springboard.debugDescription)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 2))
        XCTAssertTrue(springboard.staticTexts["Empty Workout"].firstMatch.exists)
        XCTAssertTrue(springboard.staticTexts["Workout in progress"].firstMatch.exists)
        XCTAssertFalse(springboard.staticTexts["Open WGJ for the latest distance"].exists)
        let screenshot = XCTAttachment(screenshot: springboard.screenshot())
        screenshot.name = "WGJ Live Activity with in-app rest running"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        // WGJ stays asleep across the deadline. Native timer text clamps to
        // zero; "now" needs a system layout refresh, which iOS may defer.
        let due = springboard.staticTexts.matching(NSPredicate(format: "label == 'now' OR label == '0:00'")).firstMatch
        XCTAssertTrue(due.waitForExistence(timeout: 40), springboard.debugDescription)
        XCTAssertFalse(springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ago'")).firstMatch.exists)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 2))
        let finishedRest = XCTAttachment(screenshot: springboard.screenshot())
        finishedRest.name = "WGJ Live Activity after rest deadline while suspended"
        finishedRest.lifetime = .keepAlways
        add(finishedRest)
        app.activate()
        XCTAssertTrue(app.buttons["active-workout-finish-button"].waitForExistence(timeout: 8))
        XCUIDevice.shared.press(.home)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.01))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.85)))
        XCTAssertTrue(springboard.staticTexts["Empty Workout"].firstMatch.waitForExistence(timeout: 8))
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !springboard.staticTexts["Next set"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 8), .completed)
    }

    @MainActor
    func testCardioLiveActivityOpensTheActiveSessionFromNotificationCenter() {
        let app = launchLocalApp(additionalArguments: ["UITEST_ENABLE_LIVE_ACTIVITIES"])
        app.buttons["start-workout-cardio-button"].tap()
        let walk = app.buttons["cardio-quick-choice-seed-treadmill-walk"]
        XCTAssertTrue(walk.waitForExistence(timeout: 5))
        for _ in 0..<4 where !walk.isHittable { app.scrollViews.firstMatch.swipeUp() }
        walk.tap()
        let start = app.buttons["cardio-recording-primary-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Add a completed activity"].exists)
        start.tap()
        XCTAssertTrue(app.buttons["cardio-recording-finish-button"].waitForExistence(timeout: 5))
        app.buttons["cardio-recording-minimize-button"].tap()
        openLiveActivityFromNotificationCenter(title: "Treadmill Walk", app: app)
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["active-workout-finish-button"].exists)
        app.buttons["cardio-recording-options-button"].tap()
        app.buttons["Cancel Workout"].firstMatch.tap()
        app.alerts["Cancel workout?"].buttons["Cancel Workout"].tap()
        XCTAssertTrue(app.buttons["start-workout-cardio-button"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testStrengthLiveActivityOpensTheActiveWorkoutFromNotificationCenter() {
        let app = launchLocalApp(additionalArguments: ["UITEST_ENABLE_LIVE_ACTIVITIES"])
        let start = app.buttons["start-workout-empty-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        XCTAssertTrue(app.buttons["active-workout-finish-button"].waitForExistence(timeout: 8))
        openLiveActivityFromNotificationCenter(title: "Empty Workout", app: app)
        XCTAssertTrue(app.buttons["active-workout-finish-button"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func openLiveActivityFromNotificationCenter(title: String, app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.01))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.85)))
        let activity = springboard.staticTexts[title].firstMatch
        XCTAssertTrue(activity.waitForExistence(timeout: 8), springboard.debugDescription)
        // First use can include the system's per-app Live Activity prompt.
        let allow = springboard.buttons.matching(NSPredicate(format: "label == 'Allow' OR label == 'Always Allow'")).firstMatch
        if allow.exists {
            allow.tap()
            XCTAssertTrue(activity.waitForExistence(timeout: 5))
        }
        let screenshot = XCTAttachment(screenshot: springboard.screenshot())
        screenshot.name = "Lock Screen Live Activity - \(title)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        activity.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 8))
    }

    @MainActor
    func testPreviousPerformanceHydrationPreservesUnsubmittedSessionNameAndNotes() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS"],
            environment: ["UITEST_ACTIVE_WORKOUT_PREVIOUS_PERFORMANCE_DELAY_MS": "15000"])
        let start = app.buttons["start-workout-empty-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let add = app.buttons["active-workout-empty-add-exercise-button"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let select = app.buttons.matching(NSPredicate(format: "label == %@", "Select Barbell Bench Press")).firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 8))
        for _ in 0..<5 where !select.isHittable { app.scrollViews.firstMatch.swipeUp() }
        select.tap()
        let expand = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", "-expand-button")).firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        for _ in 0..<5 where !expand.isHittable { app.scrollViews.firstMatch.swipeUp() }
        expand.tap()
        let name = app.textFields["active-workout-name-field"]
        for _ in 0..<5 where !name.isHittable { app.scrollViews.firstMatch.swipeDown() }
        XCTAssertTrue(name.isHittable)
        name.tap()
        name.typeText(" draft")
        let expectedName = name.value as? String
        let notes = app.descendants(matching: .any).matching(identifier: "active-workout-notes-field").firstMatch
        XCTAssertTrue(notes.exists)
        notes.tap()
        notes.typeText("Keep these notes")
        let expectedNotes = notes.value as? String
        // Wait for actual history values: this completes the metadata-only
        // coordinator revision that used to overwrite both header drafts.
        // Set zero is a warmup; the fixture's history contains working sets.
        XCTAssertTrue(app.buttons["workout-set-1-use-last-button"].waitForExistence(timeout: 25))
        XCTAssertEqual(name.value as? String, expectedName)
        XCTAssertTrue(expectedName?.contains("draft") == true)
        XCTAssertEqual(notes.value as? String, expectedNotes)
        XCTAssertTrue(expectedNotes?.contains("Keep these notes") == true)
    }

    @MainActor
    func testCardioRouteStoryLoadsFromHistoryAndSharesAnImage() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_HISTORY_CARDIO_ROUTE"])
        app.buttons["History"].firstMatch.tap()
        XCTAssertTrue(app.buttons["history-session-card"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Workout Actions"].firstMatch.tap()
        app.buttons["Share Workout"].firstMatch.tap()
        XCTAssertTrue(app.otherElements["workout-share-cardio-story"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.images["workout-share-cardio-route"].waitForExistence(timeout: 8))
        let route = app.images["workout-share-cardio-route"]
        let routeY = route.frame.minY
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertLessThan(route.frame.minY, routeY)
        XCTAssertTrue(app.buttons["workout-share-preview-share-button"].isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Outdoor cardio story with recorded route"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["workout-share-preview-share-button"].tap()
        XCTAssertTrue(app.cells["Copy"].firstMatch.waitForExistence(timeout: 8))
        app.cells["Copy"].firstMatch.tap()
        XCTAssertTrue(app.buttons["workout-share-preview-share-button"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testStandaloneCardioOptionsOnlyOfferCancelAndCanKeepRecording() {
        let app = launchLocalApp()
        let start = app.buttons["start-workout-empty-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let addCardio = app.buttons["active-workout-add-cardio-button"]
        XCTAssertTrue(addCardio.waitForExistence(timeout: 8))
        addCardio.tap()
        let walk = app.buttons["cardio-quick-choice-seed-treadmill-walk"]
        XCTAssertTrue(walk.waitForExistence(timeout: 5))
        for _ in 0..<4 where !walk.isHittable { app.scrollViews.firstMatch.swipeUp() }
        walk.tap()
        let options = app.buttons["cardio-recording-options-button"]
        XCTAssertTrue(options.waitForExistence(timeout: 8))
        options.tap()
        XCTAssertFalse(app.buttons["Add Exercise"].exists)
        app.buttons["Cancel Workout"].firstMatch.tap()
        let cancelAlert = app.alerts["Cancel workout?"]
        XCTAssertTrue(cancelAlert.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Centered cardio discard alert"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        cancelAlert.buttons["Keep Recording"].tap()
        XCTAssertTrue(app.buttons["cardio-recording-primary-button"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["active-workout-finish-button"].exists)
    }

    @MainActor
    func testStandaloneCardioMinimizesAndResumesDirectlyInActivityScreen() {
        let app = launchLocalApp()
        let cardio = app.buttons["start-workout-cardio-button"]
        XCTAssertTrue(cardio.waitForExistence(timeout: 8))
        let quickStartScreenshot = XCTAttachment(screenshot: app.screenshot())
        quickStartScreenshot.name = "Matching workout and cardio quick start"
        quickStartScreenshot.lifetime = .keepAlways
        add(quickStartScreenshot)
        cardio.tap()
        let walk = app.buttons["cardio-quick-choice-seed-outdoor-walk"]
        XCTAssertTrue(walk.waitForExistence(timeout: 5))
        walk.tap()
        let primary = app.buttons["cardio-recording-primary-button"]
        XCTAssertTrue(primary.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["active-workout-finish-button"].exists)
        XCTAssertFalse(app.buttons["active-workout-empty-add-exercise-button"].exists)
        XCTAssertFalse(app.buttons["Add a completed activity"].exists)
        let activityScreenshot = XCTAttachment(screenshot: app.screenshot())
        activityScreenshot.name = "Standalone outdoor activity screen"
        activityScreenshot.lifetime = .keepAlways
        add(activityScreenshot)
        app.buttons["cardio-recording-minimize-button"].tap()
        let resume = app.buttons["active-workout-strip"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(primary.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["active-workout-finish-button"].exists)
        app.buttons["cardio-recording-options-button"].tap()
        app.buttons["Cancel Workout"].firstMatch.tap()
        let cancel = app.alerts["Cancel workout?"].buttons["Cancel Workout"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        cancel.tap()
        XCTAssertTrue(primary.waitForNonExistence(timeout: 8))

        app.terminate()
        app.launchArguments.removeAll { $0 == "UITEST_RESET_ACTIVE_WORKOUT_SNAPSHOT" }
        app.launch()
        let continueLocally = app.buttons["Continue Locally"].firstMatch
        XCTAssertTrue(continueLocally.waitForExistence(timeout: 8))
        continueLocally.tap()
        let start = app.buttons["start-workout-empty-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(primary.exists)
        XCTAssertFalse(resume.exists)
        start.tap()
        XCTAssertTrue(app.buttons["active-workout-finish-button"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testOutdoorGPSFinishReviewsRecordedStatsAndNotesBeforeSaving() {
        verifyOutdoorFinish(hasRoute: true, bike: false)
    }

    @MainActor
    func testOutdoorBikeFinishShowsSpeedAndPreservesRouteSharing() {
        verifyOutdoorFinish(hasRoute: true, bike: true)
    }

    @MainActor
    func testOutdoorFinishWithoutGPSKeepsRecordedTimeAndManualDistanceFallback() {
        verifyOutdoorFinish(hasRoute: false, bike: false)
    }

    @MainActor
    func testReopeningManualOutdoorDistanceCanBeEditedWithoutGPSLabel() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_PAUSED_OUTDOOR_CARDIO",
            "UITEST_COMPLETED_MANUAL_OUTDOOR_CARDIO", "UITEST_NO_GPS_DISTANCE"])
        let edit = app.buttons["Edit Result"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        let distance = app.staticTexts["cardio-result-recorded-distance"]
        XCTAssertTrue(distance.waitForExistence(timeout: 8))
        XCTAssertTrue(distance.label.replacingOccurrences(of: ",", with: ".").contains("2.5"))
        XCTAssertFalse(app.staticTexts["GPS distance"].exists)
        app.buttons["Edit recorded distance"].tap()
        let field = app.textFields["cardio-result-distance-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertEqual((field.value as? String)?.replacingOccurrences(of: ",", with: "."), "2.5")
        XCTAssertFalse(app.staticTexts["GPS distance"].exists)
        XCTAssertFalse(app.staticTexts["cardio-result-recorded-distance"].exists)
        XCTAssertTrue(app.staticTexts["Review your result before saving."].exists)
        app.buttons["cardio-result-save-button"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        XCTAssertTrue(distance.waitForExistence(timeout: 8))
        app.buttons["Edit recorded distance"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertEqual((field.value as? String)?.replacingOccurrences(of: ",", with: "."), "2.5")
        XCTAssertFalse(app.staticTexts["GPS distance"].exists)
    }

    @MainActor
    private func verifyOutdoorFinish(hasRoute: Bool, bike: Bool) {
        var arguments = ["UITEST_SEED_PAUSED_OUTDOOR_CARDIO"]
        if bike { arguments.append("UITEST_OUTDOOR_BIKE") }
        if !hasRoute { arguments.append("UITEST_NO_GPS_DISTANCE") }
        let app = launchLocalApp(additionalArguments: arguments)
        let resume = app.buttons["active-workout-strip"]
        if resume.exists { resume.tap() }
        XCTAssertTrue(app.buttons["cardio-recording-primary-button"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[bike ? "Avg. speed" : "Avg. pace"].waitForExistence(timeout: 8))
        app.buttons["cardio-recording-finish-button"].tap()
        app.buttons["cardio-recording-confirm-finish-button"].firstMatch.tap()
        let time = app.staticTexts["cardio-result-recorded-duration"]
        XCTAssertTrue(time.waitForExistence(timeout: 8))
        XCTAssertFalse(app.textFields["cardio-result-duration-field"].exists)
        XCTAssertFalse(app.buttons["cardio-result-detail-toggle"].exists)
        let distance = app.staticTexts["cardio-result-recorded-distance"]
        if hasRoute {
            XCTAssertTrue(distance.exists)
            XCTAssertTrue(distance.label.replacingOccurrences(of: ",", with: ".").contains("2.35"), distance.label)
            XCTAssertFalse(app.textFields["cardio-result-distance-field"].exists)
        } else {
            XCTAssertFalse(distance.exists)
            let field = app.textFields["cardio-result-distance-field"]
            XCTAssertTrue(field.exists)
            field.tap()
            field.typeText("2.5")
        }
        let notes = app.textFields["cardio-result-notes-field"]
        if !notes.isHittable { app.swipeUp() }
        XCTAssertTrue(notes.isHittable, app.debugDescription)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = bike ? "Outdoor bike recorded result" : hasRoute ? "Outdoor GPS finish review" : "Outdoor missing GPS distance fallback"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        notes.tap()
        notes.typeText("Felt good")
        app.buttons["cardio-result-save-button"].tap()
        XCTAssertTrue(app.otherElements["workout-completion-summary"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Felt good"].waitForExistence(timeout: 5))
        let summaryScreenshot = XCTAttachment(screenshot: app.screenshot())
        summaryScreenshot.name = "Outdoor result saved with notes"
        summaryScreenshot.lifetime = .keepAlways
        add(summaryScreenshot)
        app.buttons["Share"].firstMatch.tap()
        XCTAssertTrue(app.otherElements["workout-share-cardio-story"].waitForExistence(timeout: 8))
        let route = app.images["workout-share-cardio-route"]
        if hasRoute { XCTAssertTrue(route.waitForExistence(timeout: 10)) }
        else { XCTAssertFalse(route.exists) }
    }

    @MainActor
    func testStandaloneIndoorCardioFinishesThroughDistanceEntryAndWorkoutSummary() {
        let app = launchLocalApp()
        let cardio = app.buttons["start-workout-cardio-button"]
        XCTAssertTrue(cardio.waitForExistence(timeout: 8))
        cardio.tap()
        let walk = app.buttons["cardio-quick-choice-seed-treadmill-walk"]
        XCTAssertTrue(walk.waitForExistence(timeout: 5))
        for _ in 0..<4 where !walk.isHittable { app.scrollViews.firstMatch.swipeUp() }
        walk.tap()
        let primary = app.buttons["cardio-recording-primary-button"]
        XCTAssertTrue(primary.waitForExistence(timeout: 8))
        primary.tap()
        let finish = app.buttons["cardio-recording-finish-button"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        let finishAlert = app.alerts["Finish activity?"]
        XCTAssertTrue(finishAlert.waitForExistence(timeout: 4))
        finishAlert.buttons["Keep Recording"].tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        XCTAssertFalse(app.textFields["cardio-result-distance-field"].exists)
        finish.tap()
        XCTAssertTrue(finishAlert.waitForExistence(timeout: 4))
        let confirmFinish = finishAlert.buttons["cardio-recording-confirm-finish-button"].firstMatch
        XCTAssertTrue(confirmFinish.waitForExistence(timeout: 4))
        let finishScreenshot = XCTAttachment(screenshot: app.screenshot())
        finishScreenshot.name = "Centered cardio finish confirmation"
        finishScreenshot.lifetime = .keepAlways
        add(finishScreenshot)
        confirmFinish.tap()
        let distance = app.textFields["cardio-result-distance-field"]
        XCTAssertTrue(distance.waitForExistence(timeout: 8))
        distance.tap()
        distance.typeText("0.25")
        app.buttons["cardio-result-save-button"].tap()
        XCTAssertTrue(app.otherElements["workout-completion-summary"].waitForExistence(timeout: 10))
        XCTAssertFalse(primary.exists)
        app.buttons["Share"].firstMatch.tap()
        XCTAssertTrue(app.otherElements["workout-share-cardio-story"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.images["workout-share-cardio-route"].exists)
        let storyScreenshot = XCTAttachment(screenshot: app.screenshot())
        storyScreenshot.name = "Indoor cardio story"
        storyScreenshot.lifetime = .keepAlways
        add(storyScreenshot)
        let share = app.buttons["workout-share-preview-share-button"]
        XCTAssertTrue(share.isEnabled)
        share.tap()
        XCTAssertTrue(app.cells["Copy"].firstMatch.waitForExistence(timeout: 8))
        activityShareCloseButton(in: app).tap()
        XCTAssertTrue(share.waitForExistence(timeout: 8))
    }

    @MainActor
    func testGymLogoSecretUnlocksOptionalModeAndPersists() {
        let app = launchLocalApp(additionalArguments: ["UITEST_RESET_GYM_EASTER_EGGS"])
        func openSettings() {
            app.buttons["Profile"].firstMatch.tap()
            let settings = app.buttons["profile-settings-tile"]
            for _ in 0..<12 where !settings.isHittable { app.swipeUp() }
            XCTAssertTrue(settings.isHittable)
            settings.tap()
            XCTAssertTrue(app.buttons["gym-secret-logo"].waitForExistence(timeout: 5))
        }
        openSettings()
        XCTAssertFalse(app.switches["gym-bro-mode-toggle"].exists)
        for _ in 0..<6 { app.buttons["gym-secret-logo"].tap() }
        XCTAssertFalse(app.switches["gym-bro-mode-toggle"].exists)
        app.buttons["gym-secret-logo"].tap()
        let toggle = app.switches["gym-bro-mode-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertTrue(app.staticTexts["Gym-bro mode unlocked."].exists)
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Gym-bro mode unlocked"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
        app.launchArguments.removeAll { $0 == "UITEST_RESET_GYM_EASTER_EGGS" }
        app.launch()
        let local = app.buttons["Continue Locally"].firstMatch
        XCTAssertTrue(local.waitForExistence(timeout: 8))
        local.tap()
        openSettings()
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "0")
    }

    @MainActor
    func testGymSearchSecretKeepsNormalSearchWorking() {
        let app = launchLocalApp()
        openExercisesTab(in: app)
        let search = app.textFields["exercises-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("motivation")
        let message = app.staticTexts["gym-search-easter-egg"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertEqual(message.label, "No results. We go jim.")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Gym search secret"
        attachment.lifetime = .keepAlways
        add(attachment)
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + "excuses")
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7) + "bench")
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: message)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["Barbell Bench Press"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testGymWarmupSaluteLeavesSetEditingAvailable() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW"])
        let start = app.buttons["start-workout-template-start-button-review-fixture"]
        for _ in 0..<5 where !start.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        app.buttons["template-preview-start-button"].tap()
        let expand = app.buttons["active-workout-exercise-ui-test-bench-expand-button"]
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        expand.tap()
        let actions = app.buttons["workout-set-actions-button-0"].firstMatch
        for _ in 0..<5 {
            if actions.isHittable && actions.frame.maxY < app.frame.maxY - 160 { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        actions.tap()
        app.buttons["Mark as warmup"].firstMatch.tap()
        let salute = app.buttons["gym-warmup-salute"]
        XCTAssertTrue(salute.waitForExistence(timeout: 5))
        salute.tap()
        XCTAssertTrue(app.staticTexts["Respect the empty bar. It was here before you."].exists)
        XCTAssertTrue(app.textFields["workout-set-0-weight-field"].isEnabled)
        XCTAssertTrue(app.buttons["workout-set-0-completion-button"].isEnabled)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Empty-bar salute"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testGymBroRecapStillOffersHistoryAndShare() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "-wgj.gymBro.enabled", "YES"])
        finishTemplateReviewFixture(in: app)
        let keep = app.buttons["active-workout-template-review-keep-button"]
        XCTAssertTrue(keep.waitForExistence(timeout: 8))
        keep.tap()
        let egg = app.descendants(matching: .any)["gym-completion-easter-egg"].firstMatch
        XCTAssertTrue(egg.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["View History"].isHittable)
        XCTAssertTrue(app.buttons["Share"].firstMatch.isHittable)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Gym-bro workout recap"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["View History"].tap()
        XCTAssertTrue(app.staticTexts["400 kg"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor
    func testTemplateWorkoutCanLogWhilePreviousSetsLoad() {
        let app = launchLocalApp(
            additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS"],
            environment: ["UITEST_ACTIVE_WORKOUT_PREVIOUS_PERFORMANCE_DELAY_MS": "12000"]
        )
        openPreviousTemplateFixture(in: app)

        let fill = app.buttons["workout-set-0-use-last-button"]
        let weight = app.textFields["workout-set-0-weight-field"]
        let reps = app.textFields["workout-set-0-reps-field"]
        XCTAssertTrue(weight.exists)
        XCTAssertFalse(fill.exists)
        tapDropsetElement(weight, in: app)
        weight.typeText("67")
        XCTAssertFalse(fill.exists)

        XCTAssertTrue(fill.waitForExistence(timeout: 18))
        XCTAssertTrue((weight.value as? String)?.hasPrefix("67") == true)
        tapDropsetElement(fill, in: app)
        XCTAssertEqual(weight.value as? String, "67 kilograms")
        XCTAssertEqual(reps.value as? String, "8 reps")
    }

    @MainActor
    func testAddingSetKeepsPreviousPerformanceLoadRunning() {
        let app = launchLocalApp(
            additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS"],
            environment: ["UITEST_ACTIVE_WORKOUT_PREVIOUS_PERFORMANCE_DELAY_MS": "20000"]
        )
        openPreviousTemplateFixture(in: app)

        let fill = app.buttons["workout-set-0-use-last-button"]
        XCTAssertFalse(fill.waitForExistence(timeout: 6))
        let actions = app.buttons["workout-set-actions-button-0"].firstMatch
        tapDropsetElement(actions, in: app)
        app.buttons["Insert below"].firstMatch.tap()
        XCTAssertTrue(app.textFields["workout-set-1-weight-field"].waitForExistence(timeout: 4))
        XCTAssertFalse(fill.exists)

        // A fresh 20-second request would still be waiting at this deadline.
        XCTAssertTrue(fill.waitForExistence(timeout: 14))
    }

    @MainActor
    func testExerciseRotationIsAvailableWhilePreviousSetsLoad() {
        let app = launchLocalApp(
            additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS",
                                  "UITEST_TEMPLATE_PREVIOUS_ALTERNATE_ONLY", "UITEST_TEMPLATE_ROTATION"],
            environment: ["UITEST_ACTIVE_WORKOUT_PREVIOUS_PERFORMANCE_DELAY_MS": "20000"]
        )
        openPreviousTemplateFixture(in: app)

        let nextExercise = app.descendants(matching: .any)
            .matching(identifier: "active-workout-exercise-ui-test-bench-component-summary-next").firstMatch
        let preview = app.buttons["preview-other-workout"]
        XCTAssertTrue(nextExercise.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.exists)

        let actions = app.buttons["active-workout-exercise-ui-test-bench-actions-button"]
        tapDropsetElement(actions, in: app)
        app.buttons["workout-exercise-choose-component-button"].firstMatch.tap()
        XCTAssertTrue(app.buttons["active-workout-component-option-ui-test-incline"].waitForExistence(timeout: 5))
        app.buttons["active-workout-component-picker-close-button"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 24))
    }

    @MainActor
    func testTemplateLastSkipsEmptyWorkoutAndOtherTemplate() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS"])
        openPreviousTemplateFixture(in: app)
        XCTAssertFalse(app.staticTexts["no-template-history"].exists)
        XCTAssertFalse(app.buttons["preview-other-workout"].exists)
        let fill = app.buttons["workout-set-0-use-last-button"]
        for _ in 0..<5 {
            if fill.isHittable && fill.frame.maxY < app.frame.maxY - 160 { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(fill.waitForExistence(timeout: 5))
        fill.tap()
        XCTAssertEqual(app.textFields["workout-set-0-weight-field"].value as? String, "50 kilograms")
        XCTAssertEqual(app.textFields["workout-set-0-reps-field"].value as? String, "8 reps")
    }

    @MainActor
    func testOtherWorkoutRequiresPreviewAndExplicitCopy() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS", "UITEST_TEMPLATE_PREVIOUS_ALTERNATE_ONLY"])
        openPreviousTemplateFixture(in: app)
        let preview = app.buttons["preview-other-workout"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["no-template-history"].exists)
        XCTAssertFalse(app.buttons["workout-set-0-use-last-button"].exists)
        XCTAssertEqual(app.textFields["workout-set-0-reps-field"].value as? String, "No reps entered")
        preview.tap()
        XCTAssertTrue(app.staticTexts["From Other Workout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["80 kg × 8 reps"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Preview values from another workout"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["workout-set-0-use-last-button"].exists)
        preview.tap()
        app.buttons["use-other-workout-values"].tap()
        let weight = app.textFields["workout-set-0-weight-field"]
        for _ in 0..<5 where !weight.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertEqual(weight.value as? String, "80 kilograms")
        XCTAssertEqual(app.textFields["workout-set-0-reps-field"].value as? String, "8 reps")
        XCTAssertFalse(app.buttons["workout-set-0-use-last-button"].exists)
    }

    @MainActor
    func testTemplateLastRemapsAfterMarkingSetAsWarmup() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS", "UITEST_TEMPLATE_PREVIOUS_WARMUP"])
        openPreviousTemplateFixture(in: app)
        markFirstSetAsWarmup(in: app)
        let fill = app.buttons["workout-set-0-use-last-button"]
        XCTAssertTrue(fill.waitForExistence(timeout: 5))
        tapDropsetElement(fill, in: app)
        XCTAssertEqual(app.textFields["workout-set-0-weight-field"].value as? String, "20 kilograms")
        XCTAssertEqual(app.textFields["workout-set-0-reps-field"].value as? String, "10 reps")
    }

    @MainActor
    func testOtherWorkoutPreviewRemapsAfterMarkingSetAsWarmup() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS", "UITEST_TEMPLATE_PREVIOUS_WARMUP", "UITEST_TEMPLATE_PREVIOUS_ALTERNATE_ONLY"])
        openPreviousTemplateFixture(in: app)
        markFirstSetAsWarmup(in: app)
        let preview = app.buttons["preview-other-workout"]
        for _ in 0..<5 where !preview.isHittable { app.scrollViews.firstMatch.swipeDown() }
        preview.tap()
        XCTAssertTrue(app.staticTexts["30 kg × 10 reps"].waitForExistence(timeout: 5))
        app.buttons["use-other-workout-values"].tap()
        let weight = app.textFields["workout-set-0-weight-field"]
        for _ in 0..<5 where !weight.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertEqual(weight.value as? String, "30 kilograms")
        XCTAssertEqual(app.textFields["workout-set-0-reps-field"].value as? String, "10 reps")
    }

    @MainActor
    func testNoPreviousSetsHidesOtherWorkoutOption() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW"])
        openPreviousTemplateFixture(in: app)
        XCTAssertTrue(app.staticTexts["no-template-history"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["preview-other-workout"].exists)
        XCTAssertFalse(app.buttons["workout-set-0-use-last-button"].exists)
    }

    @MainActor
    func testPreviousSetsSheetShowsMultipleSetsAndFullWidthCopyButton() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_PREVIOUS", "UITEST_TEMPLATE_PREVIOUS_ALTERNATE_ONLY", "UITEST_TEMPLATE_PREVIOUS_MULTIPLE"])
        openPreviousTemplateFixture(in: app)
        let preview = app.buttons["preview-other-workout"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        preview.tap()
        XCTAssertTrue(app.staticTexts["From Other Workout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Warmup 1"].exists)
        XCTAssertTrue(app.staticTexts["Set 2"].exists)
        let copy = app.buttons["use-other-workout-values"]
        XCTAssertTrue(copy.isHittable)
        XCTAssertGreaterThan(copy.frame.width, app.frame.width * 0.8)
        let lastSet = app.staticTexts["12 kg × 12 reps"]
        XCTAssertTrue(lastSet.isHittable)
        XCTAssertLessThan(lastSet.frame.maxY, copy.frame.minY)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Previous sets redesigned"
        attachment.lifetime = .keepAlways
        add(attachment)
        copy.tap()
        XCTAssertFalse(app.navigationBars["Previous sets"].exists)
    }

    @MainActor
    private func markFirstSetAsWarmup(in app: XCUIApplication) {
        let actions = app.buttons["workout-set-actions-button-0"].firstMatch
        tapDropsetElement(actions, in: app)
        app.buttons["Mark as warmup"].firstMatch.tap()
    }

    @MainActor
    private func openPreviousTemplateFixture(in app: XCUIApplication) {
        let start = app.buttons["start-workout-template-start-button-review-fixture"]
        for _ in 0..<5 where !start.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        app.buttons["template-preview-start-button"].tap()
        let expand = app.buttons["active-workout-exercise-ui-test-bench-expand-button"]
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        expand.tap()
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCoachBriefShowsRollingWindowAndBaselineDetails() {
        let app = launchLocalApp(additionalArguments: ["MARKETING_SHOWCASE"])
        app.buttons["Profile"].firstMatch.tap()
        let profile = app.scrollViews["profile-content-root"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        let brief = app.buttons["profile-coach-brief-widget-button"]
        XCTAssertTrue(brief.waitForExistence(timeout: 10))
        for _ in 0..<18 {
            if brief.isHittable, brief.frame.maxY < profile.frame.maxY - 100 { break }
            scrollVertically(profile)
        }
        XCTAssertTrue(brief.isHittable)
        XCTAssertTrue(brief.label.contains("Last 7 days"))
        attachCoachScreen("Coach Brief profile card", in: app)
        brief.tap()

        let detail = app.scrollViews["profile-coach-analysis-sheet"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(detail.staticTexts["Last 7 days"].exists)
        XCTAssertTrue(detail.staticTexts["6 earlier seven-day periods with workouts"].exists)
        XCTAssertTrue(detail.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Baseline ·")).firstMatch.exists)
        attachCoachScreen("Coach Brief detail", in: app)

        let question = detail.buttons["profile-coach-follow-up-whatChanged"]
        for _ in 0..<10 where !question.isHittable { scrollVertically(detail) }
        XCTAssertTrue(question.isHittable)
        question.tap()
        XCTAssertTrue(detail.staticTexts["profile-coach-follow-up-answer"].waitForExistence(timeout: 8))
        app.buttons["profile-coach-analysis-done"].tap()
        XCTAssertTrue(detail.waitForNonExistence(timeout: 4))
    }

    @MainActor
    private func attachCoachScreen(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testProfileWidgetReorderPersistsAfterClosingManager() {
        let app = launchLocalApp()
        app.buttons["Profile"].firstMatch.tap()
        let manage = app.buttons["profile-dashboard-manage-button"]
        for _ in 0..<8 where !manage.isHittable { app.swipeUp() }
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        manage.tap()
        app.buttons["profile-widgets-reorder-button"].tap()
        let up = app.buttons["profile-widget-move-up-weeklyGoals"]
        XCTAssertTrue(up.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Reorder Weekly Goal"].exists)
        XCTAssertFalse(app.buttons["Reorder PRs"].exists)
        up.tap()
        // Both arrow directions work without entering native drag edit mode.
        app.buttons["profile-widget-move-down-weeklyGoals"].tap()
        up.tap()
        XCTAssertFalse(app.buttons["profile-widget-move-up-weeklyGoals"].isEnabled)
        // Move a second row while the first save may still be completing.
        app.buttons["profile-widget-move-up-weeklyMuscleHeatmap"].tap()
        app.buttons["profile-widget-move-up-weeklyMuscleHeatmap"].tap()
        let done = app.buttons["profile-widgets-done-button"]
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: done)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 5), .completed)
        done.tap()
        manage.tap()
        let heatmap = app.staticTexts["Muscle Heatmap"].firstMatch
        let prs = app.staticTexts["PRs"]
        XCTAssertTrue(prs.waitForExistence(timeout: 5))
        let cells = app.cells.allElementsBoundByIndex
        let heatmapIndex = cells.firstIndex { $0.staticTexts["Muscle Heatmap"].exists }
        let goalIndex = cells.firstIndex { $0.staticTexts["Weekly Goal"].exists }
        let prsIndex = cells.firstIndex { $0.staticTexts["PRs"].exists }
        XCTAssertNotNil(heatmapIndex)
        XCTAssertNotNil(goalIndex)
        XCTAssertNotNil(prsIndex)
        XCTAssertLessThan(heatmapIndex ?? 99, goalIndex ?? 0)
        XCTAssertLessThan(goalIndex ?? 99, prsIndex ?? 0)
        XCTAssertTrue(heatmap.exists)
    }

    @MainActor
    func testProfileBodyweightTrendPickerAndExerciseHeadings() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_PROFILE_BODYWEIGHT", "UITEST_SEED_EXERCISE_PROGRESS"])
        app.buttons["Profile"].firstMatch.tap()
        let manage = app.buttons["profile-dashboard-manage-button"]
        for _ in 0..<8 where !manage.isHittable { app.swipeUp() }
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        manage.tap()

        func addTrend(search: String, exercise: String, metric: String) {
            let add = app.buttons["profile-widget-add-exerciseTrend"]
            for _ in 0..<10 where !add.isHittable { app.swipeUp() }
            XCTAssertTrue(add.isHittable)
            add.tap()
            let searchField = app.searchFields.firstMatch
            XCTAssertTrue(searchField.waitForExistence(timeout: 5))
            searchField.tap()
            searchField.typeText(search)
            let option = app.buttons.containing(.staticText, identifier: exercise).firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            XCTAssertTrue(option.staticTexts[metric].exists)
            option.tap()
            XCTAssertTrue(app.staticTexts["\(metric) — \(exercise)"].waitForExistence(timeout: 5))
        }
        // The default request is 1RM; reps-only exercises must remain searchable.
        addTrend(search: "pull", exercise: "Pull-Up", metric: "Max Reps Trend")
        addTrend(search: "bench", exercise: "Barbell Bench Press", metric: "1RM Trend")
        func editBench(from title: String, to metric: String, segment: String) {
            let row = app.cells.containing(.staticText, identifier: title).firstMatch
            let edit = row.buttons["Edit Trend"]
            for _ in 0..<10 where !edit.isHittable { app.swipeDown() }
            XCTAssertTrue(edit.isHittable)
            edit.tap()
            let picker = app.segmentedControls["profile-widget-trend-metric-picker"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.buttons[segment].tap()
            let search = app.searchFields.firstMatch
            search.tap()
            search.typeText("bench")
            let option = app.buttons.containing(.staticText, identifier: "Barbell Bench Press").firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            XCTAssertTrue(option.staticTexts[metric].exists)
            option.tap()
            XCTAssertTrue(app.staticTexts["\(metric) — Barbell Bench Press"].waitForExistence(timeout: 5))
        }
        editBench(from: "1RM Trend — Barbell Bench Press", to: "Max Reps Trend", segment: "Max Reps")
        editBench(from: "Max Reps Trend — Barbell Bench Press", to: "1RM Trend", segment: "1RM")
        app.buttons["Done"].tap()
        let title = app.staticTexts["Max Reps Trend — Pull-Up"]
        for _ in 0..<12 where !title.isHittable { app.swipeUp() }
        XCTAssertTrue(title.isHittable)
        XCTAssertTrue(app.staticTexts["10 reps"].exists)
        let graph = app.otherElements["profile-exercise-trend-chart-fixture-pull-up-maxReps"].firstMatch
        XCTAssertGreaterThan(graph.frame.width, 100)
        for _ in 0..<12 {
            if graph.frame.minY > 150 && graph.frame.maxY < app.frame.maxY - 120 { break }
            let down = graph.frame.minY <= 150
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: down ? 0.45 : 0.65))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: down ? 0.65 : 0.45)))
        }
        XCTAssertGreaterThan(graph.frame.minY, 100)
        XCTAssertLessThan(graph.frame.maxY, app.frame.maxY - 100)
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        let selectedContext = app.staticTexts["profile-trend-context-fixture-pull-up-maxReps"]
        let selectedFirst = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "8 reps"), object: selectedContext)
        XCTAssertEqual(XCTWaiter.wait(for: [selectedFirst], timeout: 3), .completed, selectedContext.label)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Profile bodyweight trend and exercise heading"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let weightedTitle = app.staticTexts["1RM Trend — Barbell Bench Press"]
        for _ in 0..<6 where !weightedTitle.isHittable { app.swipeUp() }
        XCTAssertTrue(weightedTitle.isHittable)
        XCTAssertFalse(app.staticTexts["Max Reps Trend — Barbell Bench Press"].exists)
    }

    @MainActor
    func testThemeSelectionPersistsAndKeepsSettingsNavigation() {
        let app = launchLocalApp()

        func openThemePicker() {
            let profile = app.buttons["Profile"].firstMatch
            XCTAssertTrue(profile.waitForExistence(timeout: 8))
            profile.tap()
            let settings = app.buttons["profile-settings-tile"]
            for _ in 0..<10 where !settings.isHittable { app.swipeUp() }
            XCTAssertTrue(settings.isHittable)
            settings.tap()
            let themes = app.buttons["settings-app-theme-tile"]
            XCTAssertTrue(themes.waitForExistence(timeout: 5))
            themes.tap()
            XCTAssertTrue(app.buttons["app-theme-original"].waitForExistence(timeout: 5))
        }

        openThemePicker()
        for theme in ["mintCondition", "wheyTooPurple", "sunsOutGunsOut", "electricStrength"] {
            let option = app.buttons["app-theme-\(theme)"]
            for _ in 0..<4 where !option.isHittable { app.swipeUp() }
            XCTAssertTrue(option.isHittable)
            option.tap()
            XCTAssertEqual(option.value as? String, "Selected")
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Theme-\(theme)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        app.terminate()
        app.launch()
        let continueLocally = app.buttons["Continue Locally"].firstMatch
        XCTAssertTrue(continueLocally.waitForExistence(timeout: 8))
        continueLocally.tap()
        openThemePicker()
        let selected = app.buttons["app-theme-electricStrength"]
        for _ in 0..<4 where !selected.isHittable { app.swipeUp() }
        XCTAssertEqual(selected.value as? String, "Selected")

        let original = app.buttons["app-theme-original"]
        for _ in 0..<4 where !original.isHittable { app.swipeDown() }
        original.tap()
        XCTAssertEqual(original.value as? String, "Selected")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["settings-app-theme-tile"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testChristmasThemeSelectionCelebrationAndAnnualAvailability() {
        let app = launchLocalApp(
            additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW"],
            environment: ["UITEST_THEME_DATE": "2026-12-15T12:00:00Z"]
        )
        func openPicker() {
            app.buttons["Profile"].firstMatch.tap()
            let settings = app.buttons["profile-settings-tile"]
            for _ in 0..<12 where !settings.isHittable { app.swipeUp() }
            XCTAssertTrue(settings.isHittable)
            settings.tap()
            app.buttons["settings-app-theme-tile"].tap()
            XCTAssertTrue(app.buttons["app-theme-original"].waitForExistence(timeout: 5))
        }
        func choose(_ name: String) {
            let option = app.buttons["app-theme-\(name)"]
            for _ in 0..<8 where !option.isHittable { app.swipeUp() }
            XCTAssertTrue(option.isHittable)
            option.tap()
            XCTAssertEqual(option.value as? String, "Selected")
        }
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func relaunch(_ date: String) {
            app.terminate()
            app.launchEnvironment["UITEST_THEME_DATE"] = date
            app.launch()
            let local = app.buttons["Continue Locally"].firstMatch
            XCTAssertTrue(local.waitForExistence(timeout: 8))
            local.tap()
        }

        openPicker()
        choose("mintCondition")
        choose("christmas")
        app.swipeUp()
        capture("Christmas theme picker")
        app.buttons["Start Workout"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Merry Liftmas!"].waitForExistence(timeout: 5))
        capture("Christmas workout home")
        openPreviousTemplateFixture(in: app)
        let weight = app.textFields["workout-set-0-weight-field"]
        for _ in 0..<5 where !weight.isHittable { app.scrollViews.firstMatch.swipeUp() }
        weight.tap()
        weight.typeText("50")
        let reps = app.textFields["workout-set-0-reps-field"]
        reps.tap()
        reps.typeText("8")
        app.buttons["workout-set-0-completion-button"].tap()
        capture("Christmas active workout")
        app.buttons["active-workout-finish-button"].tap()
        let save = app.buttons["Finish and Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.staticTexts["Sleigh all day. You earned this."].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["View History"].isHittable)
        capture("Christmas workout celebration")

        relaunch("2027-01-15T12:00:00Z")
        XCTAssertFalse(app.staticTexts["Merry Liftmas!"].exists)
        openPicker()
        XCTAssertEqual(app.buttons["app-theme-mintCondition"].value as? String, "Selected")
        for _ in 0..<5 { app.swipeUp() }
        XCTAssertFalse(app.buttons["app-theme-christmas"].exists)

        relaunch("2027-12-15T12:00:00Z")
        XCTAssertFalse(app.staticTexts["Merry Liftmas!"].exists)
        openPicker()
        XCTAssertEqual(app.buttons["app-theme-mintCondition"].value as? String, "Selected")
        choose("christmas")
        // Restore a regular theme so subsequent tests don't inherit seasonal styling.
        for _ in 0..<6 { app.swipeDown() }
        choose("original")
    }

    @MainActor
    func testBirthdayGreetingDismissalAndWorkoutCelebration() {
        let app = launchLocalApp(
            additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "-appearance.theme", "original"],
            environment: ["UITEST_BIRTHDAY_PROFILE_ID": UUID().uuidString]
        )
        XCTAssertTrue(app.staticTexts["Happy birthday, Andreas!"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Another year stronger."].exists)
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "Birthday home celebration"
        home.lifetime = .keepAlways
        add(home)
        app.buttons["birthday-dismiss-button"].tap()
        XCTAssertFalse(app.staticTexts["Happy birthday, Andreas!"].exists)
        app.terminate()
        app.launch()
        let local = app.buttons["Continue Locally"].firstMatch
        XCTAssertTrue(local.waitForExistence(timeout: 8))
        local.tap()
        XCTAssertTrue(app.buttons["start-workout-empty-button"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Happy birthday, Andreas!"].exists)
        openPreviousTemplateFixture(in: app)
        let weight = app.textFields["workout-set-0-weight-field"]
        for _ in 0..<5 where !weight.isHittable { app.scrollViews.firstMatch.swipeUp() }
        weight.tap()
        weight.typeText("50")
        let reps = app.textFields["workout-set-0-reps-field"]
        reps.tap()
        reps.typeText("8")
        app.buttons["workout-set-0-completion-button"].tap()
        app.buttons["active-workout-finish-button"].tap()
        let save = app.buttons["Finish and Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.staticTexts["Birthday reps hit different."].waitForExistence(timeout: 8))
        let recap = XCTAttachment(screenshot: app.screenshot())
        recap.name = "Birthday workout celebration"
        recap.lifetime = .keepAlways
        add(recap)
    }

    @MainActor
    func testBirthdayGreetingAtAccessibilityTextSize() {
        let app = launchLocalApp(additionalArguments: ["-appearance.theme", "original",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
            environment: ["UITEST_BIRTHDAY_PROFILE_ID": UUID().uuidString])
        let title = app.staticTexts["Happy birthday, Andreas!"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        for _ in 0..<5 where !title.isHittable { app.swipeUp() }
        XCTAssertTrue(title.isHittable)
        let dismiss = app.buttons["birthday-dismiss-button"]
        for _ in 0..<5 where !dismiss.isHittable { app.swipeDown() }
        XCTAssertTrue(dismiss.isHittable)
        dismiss.tap()
        XCTAssertFalse(title.exists)
    }

    @MainActor
    func testChristmasWelcomeAtAccessibilityTextSize() {
        let app = launchLocalApp(
            additionalArguments: ["-appearance.theme", "christmas", "-appearance.christmasYear", "2026",
                                  "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
            environment: ["UITEST_THEME_DATE": "2026-12-15T12:00:00Z"]
        )
        let greeting = app.staticTexts["Merry Liftmas!"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 8))
        for _ in 0..<5 where !greeting.isHittable { app.swipeUp() }
        XCTAssertTrue(greeting.isHittable)
        let subtitle = app.staticTexts["It’s the bulkiest season!"]
        for _ in 0..<5 where !subtitle.isHittable { app.swipeUp() }
        XCTAssertTrue(subtitle.isHittable)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Christmas accessibility greeting"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testFolderEditorCanRetryValidationFailureAndSaveOnce() {
        let app = launchLocalApp()
        let newFolder = app.buttons["start-workout-new-folder-button"]
        XCTAssertTrue(newFolder.waitForExistence(timeout: 8))
        newFolder.tap()

        let field = app.textFields["template-folder-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText(String(repeating: "A", count: 61))
        let save = app.buttons["template-folder-save-button"]
        save.tap()
        let error = app.alerts["Start Workout Error"]
        XCTAssertTrue(error.waitForExistence(timeout: 4))
        error.buttons["OK"].tap()
        XCTAssertTrue(field.exists)

        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 61) + "Sweep Folder")
        save.tap(withNumberOfTaps: 2, numberOfTouches: 1)
        XCTAssertTrue(field.waitForNonExistence(timeout: 8))
        let folder = app.staticTexts.matching(identifier: "Sweep Folder")
        XCTAssertTrue(folder.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(folder.count, 1)

        newFolder.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertTrue((field.value as? String ?? "").isEmpty || field.value as? String == "Push / Pull / Legs")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
    }

    @MainActor
    func testPrimaryStartWorkoutActionSurvivesIPadRotation() {
        let app = XCUIApplication()
        app.launchArguments = [
            "UITEST_SKIP_SPLASH",
            "UITEST_IN_MEMORY_STORE",
            "UITEST_RESET_ACTIVE_WORKOUT_SNAPSHOT",
        ]
        app.launch()

        let continueLocally = app.buttons["Continue Locally"].firstMatch
        XCTAssertTrue(continueLocally.waitForExistence(timeout: 8))
        continueLocally.tap()

        let startEmpty = app.buttons["start-workout-empty-button"]
        XCTAssertTrue(startEmpty.waitForExistence(timeout: 8))
        let isInitiallyHittable = startEmpty.isHittable
        XCTAssertTrue(isInitiallyHittable)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(startEmpty.waitForExistence(timeout: 4))
        let isLandscapeHittable = startEmpty.isHittable
        XCTAssertTrue(isLandscapeHittable)

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(startEmpty.waitForExistence(timeout: 4))
        let isPortraitHittable = startEmpty.isHittable
        XCTAssertTrue(isPortraitHittable)
    }

    @MainActor
    func testExerciseSearchAndDetailReturnPreserveQuery() {
        let app = launchLocalApp()
        openExercisesTab(in: app)

        let search = app.textFields["exercises-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("bench")

        let bench = app.buttons["exercise-catalog-detail-seed-bench-press"]
        XCTAssertTrue(bench.waitForExistence(timeout: 4))
        bench.tap()

        let detailTitle = app.staticTexts["exercise-detail-title"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertEqual(search.value as? String, "bench")
        XCTAssertTrue(bench.waitForExistence(timeout: 4))
    }

    @MainActor
    func testExerciseSearchRefocusesAfterOpeningFilter() {
        let app = launchLocalApp()
        openExercisesTab(in: app)

        let search = app.textFields["exercises-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search
            .coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: -22, dy: 0))
            .tap()
        search.typeText("bench")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 2))

        app.buttons["exercises-body-part-filter"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 2))
        app.buttons
            .matching(identifier: "exercises-body-part-dropdown")
            .matching(NSPredicate(format: "label == %@", "Any Body Part"))
            .firstMatch
            .tap()

        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 2))
        search.typeText(" press")
        XCTAssertEqual(search.value as? String, "bench press")
    }

    @MainActor
    func testActiveWorkoutStripHidesDuringExerciseSearchAndReturnsAfterDismissal() {
        let app = launchLocalApp()
        let start = app.buttons["start-workout-empty-button"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let minimize = app.buttons["active-workout-minimize-button"]
        XCTAssertTrue(minimize.waitForExistence(timeout: 8))
        minimize.tap()
        openExercisesTab(in: app)

        let strip = app.buttons["active-workout-strip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 4))
        let originalY = strip.frame.midY
        let search = app.textFields["exercises-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))

        for query in ["bench", "zzzz"] {
            search.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
            let visibleKey = app.keyboards.keys["b"]
            XCTAssertTrue(visibleKey.wait(for: \.isHittable, toEqual: true, timeout: 3),
                          "Enable the Simulator software keyboard before running this test")
            // Focusing an empty field alone must hide the strip.
            XCTAssertTrue(strip.waitForNonExistence(timeout: 3))
            for letter in query {
                app.keyboards.keys[String(letter)].firstMatch.tap()
            }
            if query == "bench" {
                XCTAssertTrue(app.staticTexts["Barbell Bench Press"].firstMatch.waitForExistence(timeout: 4))
            } else {
                XCTAssertTrue(app.staticTexts["Barbell Bench Press"].firstMatch.waitForNonExistence(timeout: 4))
            }
            XCTAssertTrue(visibleKey.isHittable)
            XCTAssertFalse(strip.exists)

            app.buttons["exercises-body-part-filter"].tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
            XCTAssertTrue(strip.waitForExistence(timeout: 3))
            XCTAssertEqual(strip.frame.midY, originalY, accuracy: 3)
            app.buttons
                .matching(identifier: "exercises-body-part-dropdown")
                .matching(NSPredicate(format: "label == %@", "Any Body Part"))
                .firstMatch.tap()
        }

        strip.tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 4))
    }

    @MainActor
    func testAssistanceContextAcrossExerciseProgressAndHistory() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS", "UITEST_ASSISTED_PROGRESS"])
        openExercisesTab(in: app)
        let search = app.textFields["exercises-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("assisted pull")
        let exercise = app.staticTexts["Assisted Pull Up"].firstMatch
        XCTAssertTrue(exercise.waitForExistence(timeout: 4))
        exercise.tap()
        let selector = app.buttons["exercise-progress-metric-selector"]
        XCTAssertTrue(selector.waitForExistence(timeout: 4))
        XCTAssertEqual(selector.value as? String, "Best-Set Reps")
        app.buttons["exercise-progress-range-allTime"].tap()
        let context = app.staticTexts["exercise-progress-set-context"]
        XCTAssertTrue(context.waitForExistence(timeout: 4))
        XCTAssertEqual(context.label, "6 reps · 20 kg assistance")
        let scroll = app.scrollViews.firstMatch
        let chart = app.otherElements["exercise-progress-chart"]
        for _ in 0..<6 {
            if chart.frame.minY > 100 && chart.frame.maxY < app.frame.maxY - 80 { break }
            scroll.swipeUp()
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Assisted pull-up progress"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["History"].firstMatch.tap()
        let card = app.buttons["history-session-card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.label.contains("6 reps · 20 kg assistance"))
        card.tap()
        let guidance = app.staticTexts["Weight is machine assistance. Less assistance is harder."]
        for _ in 0..<8 where !guidance.isHittable { app.swipeUp() }
        XCTAssertTrue(guidance.exists)
    }

    @MainActor
    func testCustomExerciseCanChooseAssistanceMeaning() {
        let app = launchLocalApp(additionalArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"])
        openExercisesTab(in: app)
        let create = app.buttons["exercises-create-button"]
        for _ in 0..<6 where !create.isHittable { app.swipeDown() }
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let picker = app.buttons["custom-exercise-load-kind"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        let menuScreenshot = XCTAttachment(screenshot: app.screenshot())
        menuScreenshot.name = "Weight meaning options"
        menuScreenshot.lifetime = .keepAlways
        add(menuScreenshot)
        app.buttons["Assistance"].firstMatch.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        let selectedAssistance = NSPredicate(format: "value == %@", "Assistance")
        expectation(for: selectedAssistance, evaluatedWith: picker)
        waitForExpectations(timeout: 3)
        let explanation = app.staticTexts["Log the machine assistance. Less assistance is harder; compare on the same machine."]
        for _ in 0..<3 where !explanation.isHittable { app.swipeUp() }
        XCTAssertTrue(explanation.exists)
        for _ in 0..<3 where !picker.isHittable { app.swipeDown() }
        verifyScrollingFilterStaysInItsRow(picker, choose: "Assistance", in: app)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Custom exercise weight meaning"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testMixedLoadProgressShowsActualSetsAndNeutralComparison() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS", "UITEST_MIXED_LOAD_PROGRESS"])
        openExercisesTab(in: app)
        let search = app.textFields["exercises-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("pull-up")
        let exercise = app.staticTexts["Pull Up"].firstMatch
        XCTAssertTrue(exercise.waitForExistence(timeout: 4))
        exercise.tap()
        let selector = app.buttons["exercise-progress-metric-selector"]
        XCTAssertTrue(selector.waitForExistence(timeout: 4))
        XCTAssertEqual(selector.value as? String, "Best-Set Reps")
        app.buttons["exercise-progress-range-allTime"].tap()
        let context = app.staticTexts["exercise-progress-set-context"]
        XCTAssertTrue(context.waitForExistence(timeout: 4))
        XCTAssertEqual(context.label, "10 kg × 6 reps")
        let note = app.otherElements["exercise-progress-load-note"]
        XCTAssertTrue(note.exists || app.staticTexts["exercise-progress-load-note"].exists)
        let scroll = app.scrollViews.firstMatch
        let chart = app.otherElements["exercise-progress-chart"]
        for _ in 0..<6 {
            if chart.frame.minY > 100 && chart.frame.maxY < app.frame.maxY - 80 { break }
            scroll.swipeUp()
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Pull-up progress with added weight"
        attachment.lifetime = .keepAlways
        add(attachment)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        let earlierSet = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "10 reps"), object: context)
        XCTAssertEqual(XCTWaiter.wait(for: [earlierSet], timeout: 3), .completed)

        for _ in 0..<6 {
            if selector.isHittable { break }
            scroll.swipeDown()
        }
        selector.tap()
        let weight = app.buttons["Heaviest Added Weight"].firstMatch
        XCTAssertTrue(weight.waitForExistence(timeout: 3))
        weight.tap()
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Heaviest Added Weight"), object: selector)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 3), .completed)
    }

    @MainActor
    func testAddedWeightContextInWorkoutComparisonAndHistory() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS", "UITEST_MIXED_LOAD_PROGRESS"])
        app.buttons["Progress"].firstMatch.tap()
        let comparisonNote = app.staticTexts["Added weight changed · compare reps at the same load"].firstMatch
        for _ in 0..<10 where !comparisonNote.isHittable { app.swipeUp() }
        XCTAssertTrue(comparisonNote.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Added weight workout comparison"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["History"].firstMatch.tap()
        let card = app.buttons["history-session-card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.label.contains("10 kg × 6 reps"))
        card.tap()
        let guidance = app.staticTexts["Weight is added weight. Bodyweight is not included."]
        XCTAssertFalse(guidance.exists)
    }

    @MainActor
    func testExerciseProgressSelectors() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_EXERCISE_PROGRESS"])
        openExercisesTab(in: app)

        let search = app.textFields["exercises-search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("bench")

        let bench = app.staticTexts["Barbell Bench Press"].firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 4))
        bench.tap()

        XCTAssertTrue(app.buttons["exercise-progress-metric-selector"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["exercise-progress-range-sixMonths"].exists)
        app.buttons["exercise-progress-range-allTime"].tap()
        XCTAssertEqual(app.buttons["exercise-progress-range-allTime"].value as? String, "Selected")
        let chart = app.otherElements["exercise-progress-chart"]
        XCTAssertTrue(chart.exists)
        XCTAssertTrue(app.otherElements["exercise-progress-timeline"].exists)
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<6 {
            if chart.frame.minY > 100 && chart.frame.maxY < app.frame.maxY - 80 { break }
            scroll.swipeUp()
        }
        XCTAssertGreaterThan(chart.frame.minY, 100)
        XCTAssertLessThan(chart.frame.maxY, app.frame.maxY - 80)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
            .press(forDuration: 0.3, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        let sixMonths = app.buttons["exercise-progress-range-sixMonths"]
        for _ in 0..<6 {
            if sixMonths.isHittable { break }
            scroll.swipeDown()
        }
        XCTAssertTrue(sixMonths.isHittable)
        sixMonths.tap()
        let selection = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "Selected"),
            object: sixMonths
        )
        XCTAssertEqual(XCTWaiter.wait(for: [selection], timeout: 3), .completed)
        XCTAssertTrue(chart.exists)

        let metricSelector = app.buttons["exercise-progress-metric-selector"]
        for _ in 0..<6 {
            if metricSelector.isHittable { break }
            scroll.swipeDown()
        }
        // Exercise in-place chart updates across different units and back again.
        // The chart must receive the new projection, not retain the previous metric.
        for metric in ["Heaviest Weight", "Total Reps", "Workout Frequency", "Estimated 1RM"] {
            metricSelector.tap()
            let option = app.buttons[metric].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 3))
            option.tap()
            let selectedMetric = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", metric),
                object: metricSelector
            )
            XCTAssertEqual(XCTWaiter.wait(for: [selectedMetric], timeout: 3), .completed)
            let updatedChart = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label CONTAINS %@", ", \(metric), 6M,"),
                object: chart
            )
            XCTAssertEqual(XCTWaiter.wait(for: [updatedChart], timeout: 3), .completed)
            XCTAssertTrue(app.otherElements["exercise-progress-timeline"].exists)
        }
    }

    @MainActor
    func testHistoryMainCardioSummaryOpensDetailWithoutHanging() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_HISTORY_MAIN_CARDIO"])

        let historyTab = app.buttons["History"].firstMatch
        XCTAssertTrue(historyTab.waitForExistence(timeout: 8))
        historyTab.tap()

        let historyCard = app.buttons["history-session-card"].firstMatch
        XCTAssertTrue(historyCard.waitForExistence(timeout: 8))
        XCTAssertTrue(historyCard.label.contains("Bench Press"))
        XCTAssertTrue(historyCard.label.contains("Bike"))
        XCTAssertFalse(historyCard.label.contains("Warm-up Walk"))
        XCTAssertFalse(historyCard.label.contains("Finisher Stairs"))
        historyCard.tap()

        XCTAssertTrue(app.staticTexts["Cardio Activities"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Bike"].waitForExistence(timeout: 4))
        XCTAssertTrue(
            app.buttons["history-detail-save-changes-button"].waitForExistence(timeout: 4)
        )
    }

    @MainActor
    func testHistoryCalendarLoadsAnotherMonthAndFiltersToOneLoggedWorkout() {
        let app = launchLocalApp(additionalArguments: ["MARKETING_SHOWCASE"])
        app.buttons["History"].firstMatch.tap()

        let calendar = app.buttons["history-calendar-button"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 8))
        calendar.tap()

        let previousMonth = app.buttons["Previous month"]
        XCTAssertTrue(previousMonth.waitForExistence(timeout: 4))
        previousMonth.tap()
        previousMonth.tap()
        app.buttons["Next month"].tap()

        let loggedDay = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "1 workout logged")).firstMatch
        XCTAssertTrue(loggedDay.waitForExistence(timeout: 6))
        loggedDay.tap()
        app.buttons["Done"].tap()

        XCTAssertTrue(app.staticTexts["1 logged workout"].waitForExistence(timeout: 6))
        let cards = app.buttons.matching(identifier: "history-session-card")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 6))
        XCTAssertTrue(cards.element(boundBy: 1).waitForNonExistence(timeout: 6))
        XCTAssertEqual(cards.count, 1)
        app.buttons["Show All"].tap()
        XCTAssertTrue(cards.element(boundBy: 1).waitForExistence(timeout: 6))
    }

    @MainActor
    func testHistoryDetailRetriesCanceledInitialLoadAfterTabReturn() {
        let app = launchLocalApp(additionalArguments: [
            "UITEST_SEED_HISTORY_MAIN_CARDIO", "UITEST_DELAY_HISTORY_DETAIL_LOAD",
        ])
        let historyTab = app.buttons["History"].firstMatch
        XCTAssertTrue(historyTab.waitForExistence(timeout: 8))
        historyTab.tap()
        let card = app.buttons["history-session-card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        XCTAssertTrue(app.navigationBars["Workout"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Cardio Activities"].exists)
        app.buttons["Start Workout"].firstMatch.tap()
        XCTAssertTrue(app.buttons["start-workout-empty-button"].waitForExistence(timeout: 4))
        historyTab.tap()
        // The retained destination must finish its own retry, without popping/reopening it.
        XCTAssertTrue(app.staticTexts["Cardio Activities"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Bike"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testWorkoutScheduleCreatesSkipsPicksAndAdvancesAfterSaving() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW", "UITEST_SEED_TEMPLATE_LIBRARY"])
        let home = app.scrollViews["start-workout-scroll-view"]
        let create = app.buttons["workout-schedule-create"]
        XCTAssertTrue(home.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["workout-schedule-next-name"].exists)
        tapDropsetElement(create, in: app)

        let addTemplate = app.buttons["workout-schedule-add-template"]
        XCTAssertTrue(addTemplate.waitForExistence(timeout: 5))
        addTemplate.tap()
        let pull = app.buttons["Library Plan 01"]
        XCTAssertTrue(pull.waitForExistence(timeout: 5))
        pull.tap()
        XCTAssertTrue(addTemplate.waitForExistence(timeout: 5))
        addTemplate.tap()
        let findTemplate = app.searchFields["Find a template"].firstMatch
        XCTAssertTrue(findTemplate.waitForExistence(timeout: 5))
        findTemplate.tap()
        findTemplate.typeText("Review Fixture")
        let push = app.buttons["Review Fixture"]
        XCTAssertTrue(push.waitForExistence(timeout: 5))
        push.tap()
        let saveSchedule = app.buttons["workout-schedule-save"]
        XCTAssertTrue(saveSchedule.waitForExistence(timeout: 5))
        saveSchedule.tap()

        let next = app.staticTexts["workout-schedule-next-name"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Library Plan 01")
        let manage = app.buttons["workout-schedule-manage"]
        tapDropsetElement(manage, in: app)
        let skip = app.buttons["workout-schedule-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        let dayOne = app.buttons["workout-schedule-set-next-1"]
        XCTAssertTrue(dayOne.waitForExistence(timeout: 5))
        dayOne.tap()
        let dayTwo = app.buttons["workout-schedule-set-next-2"]
        XCTAssertTrue(dayTwo.waitForExistence(timeout: 5))
        dayTwo.tap()
        XCTAssertTrue(dayOne.waitForExistence(timeout: 5))
        app.buttons["workout-schedule-done"].tap()
        XCTAssertEqual(next.label, "Review Fixture")
        XCTAssertEqual(app.staticTexts["workout-schedule-next-position"].label, "Day 2 of 2")
        XCTAssertFalse(app.staticTexts["Cloud backup failed"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Workout Schedule Next Up"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        tapDropsetElement(app.buttons["workout-schedule-start"], in: app)
        let previewStart = app.buttons["template-preview-start-button"]
        XCTAssertTrue(previewStart.waitForExistence(timeout: 5))
        previewStart.tap()
        let expand = app.buttons["active-workout-exercise-ui-test-bench-expand-button"]
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        expand.tap()
        let weight = app.textFields["workout-set-0-weight-field"]
        tapDropsetElement(weight, in: app)
        weight.typeText("50")
        let reps = app.textFields["workout-set-0-reps-field"]
        tapDropsetElement(reps, in: app)
        reps.typeText("8")
        tapDropsetElement(app.buttons["workout-set-0-completion-button"], in: app)
        app.buttons["active-workout-finish-button"].tap()
        let finish = app.buttons["Finish and Save"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()

        let upcoming = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Next up: Library Plan 01")).firstMatch
        XCTAssertTrue(upcoming.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["View History"].tap()
        app.buttons["Start Workout"].firstMatch.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Library Plan 01")
        XCTAssertEqual(app.staticTexts["workout-schedule-next-position"].label, "Day 1 of 2")
    }

    @MainActor
    func testTemplateLibraryScrollsToOffscreenRowsAndBack() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_LIBRARY"])
        let first = app.buttons["start-workout-template-start-button-library-plan-01"]
        let last = app.buttons["start-workout-template-start-button-library-plan-40"]
        let scroll = app.scrollViews["start-workout-scroll-view"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 8))
        for _ in 0..<5 {
            if first.exists && first.isHittable { break }
            scrollVertically(scroll)
        }
        XCTAssertTrue(first.isHittable)
        for _ in 0..<30 {
            if last.exists && last.isHittable { break }
            scrollVertically(scroll)
        }
        XCTAssertTrue(last.isHittable, "The last template should be reachable in the library")
        last.tap()
        let preview = app.scrollViews["template-preview-sheet"]
        XCTAssertTrue(preview.staticTexts["Library Plan 40"].waitForExistence(timeout: 4))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(preview.waitForNonExistence(timeout: 4))
        for _ in 0..<30 {
            if first.exists && first.isHittable { break }
            scrollVertically(scroll, towardEnd: false)
        }
        XCTAssertTrue(first.isHittable, "Scrolling back should return to the first template")
        XCTAssertTrue(app.buttons["start-workout-new-folder-button"].exists)
    }

    @MainActor
    private func scrollVertically(_ scrollView: XCUIElement, towardEnd: Bool = true) {
        let top = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.24))
        let bottom = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.76))
        let start = towardEnd ? bottom : top
        let end = towardEnd ? top : bottom
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @MainActor
    func testSummaryWorkoutShareCanCancelAndRetryAfterBackground() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW"])
        finishTemplateReviewFixture(in: app)
        let keep = app.buttons["active-workout-template-review-keep-button"]
        XCTAssertTrue(keep.waitForExistence(timeout: 8))
        keep.tap()
        let summaryShare = app.buttons["Share"].firstMatch
        XCTAssertTrue(summaryShare.waitForExistence(timeout: 8))
        summaryShare.tap()
        verifyWorkoutShareCanCancelAndRetry(in: app)
        let history = app.buttons["View History"]
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        XCTAssertTrue(history.isHittable)
        history.tap()
        XCTAssertTrue(app.staticTexts["400 kg"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["50 kg x 8"].firstMatch.exists)
    }

    @MainActor
    func testHistoryWorkoutShareCanCancelAndRetryAfterBackground() {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_HISTORY_MAIN_CARDIO"])
        app.buttons["History"].firstMatch.tap()
        XCTAssertTrue(app.buttons["history-session-card"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Workout Actions"].firstMatch.tap()
        app.buttons["Share Workout"].firstMatch.tap()
        verifyWorkoutShareCanCancelAndRetry(in: app)
        XCTAssertTrue(app.buttons["history-session-card"].firstMatch.isHittable)
    }

    @MainActor
    private func verifyWorkoutShareCanCancelAndRetry(in app: XCUIApplication) {
        let share = app.buttons["workout-share-preview-share-button"]
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        share.tap()
        let copy = app.cells["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 8), app.debugDescription)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(copy.waitForExistence(timeout: 8), app.debugDescription)
        activityShareCloseButton(in: app).tap()
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        XCTAssertTrue(share.isHittable, app.debugDescription)
        share.tap()
        let saveToFiles = app.cells["Save to Files"].firstMatch
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 8))
        saveToFiles.tap()
        let filePicker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(filePicker.waitForExistence(timeout: 8), app.debugDescription)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(filePicker.waitForExistence(timeout: 8))
        let cancel = filePicker.buttons.matching(NSPredicate(format: "label == 'Cancel' OR label == 'Close'")).firstMatch
        // Files can reopen either its browser or the last destination folder.
        if !cancel.exists {
            filePicker.buttons["BackButton"].tap()
        }
        XCTAssertTrue(cancel.waitForExistence(timeout: 4), app.debugDescription)
        cancel.tap()
        XCTAssertTrue(filePicker.waitForNonExistence(timeout: 8))
        // A destination may return to the activity list instead of ending it.
        let activityClose = activityShareCloseButton(in: app)
        if activityClose.waitForExistence(timeout: 2) {
            activityClose.tap()
        }
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        XCTAssertTrue(share.isHittable, app.debugDescription)
        share.tap()
        XCTAssertTrue(copy.waitForExistence(timeout: 8))
        copy.tap()
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        XCTAssertTrue(share.isHittable, app.debugDescription)
        app.buttons["Close"].firstMatch.tap()
    }

    @MainActor
    private func activityShareCloseButton(in app: XCUIApplication) -> XCUIElement {
        // The system share sheet uses a label on iOS 18 and an identifier on iOS 26.
        app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
            "header.closeButton", "close")).firstMatch
    }

    @MainActor
    func testTemplateReviewSurvivesBackgroundThenKeepTemplate() {
        verifyTemplateReviewSurvivesBackground(action: "keep")
    }

    @MainActor
    func testTemplateReviewSurvivesBackgroundThenUpdateTemplate() {
        verifyTemplateReviewSurvivesBackground(action: "apply")
    }

    @MainActor
    private func verifyTemplateReviewSurvivesBackground(action: String) {
        let app = launchLocalApp(additionalArguments: ["UITEST_SEED_TEMPLATE_REVIEW"])
        finishTemplateReviewFixture(in: app)
        let start = app.buttons["start-workout-template-start-button-review-fixture"]
        let previewStart = app.buttons["template-preview-start-button"]

        let keep = app.buttons["active-workout-template-review-keep-button"]
        let update = app.buttons["active-workout-template-review-apply-button"]
        XCTAssertTrue(keep.waitForExistence(timeout: 10))
        for _ in 0..<2 {
            XCUIDevice.shared.press(.home)
            if !app.wait(for: .runningBackground, timeout: 3), app.state != .runningBackgroundSuspended {
                XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
            }
            XCTAssertTrue(app.state == .runningBackground || app.state == .runningBackgroundSuspended)
            app.activate()
            XCTAssertTrue(keep.waitForExistence(timeout: 8))
            XCTAssertTrue(keep.isHittable)
            XCTAssertTrue(update.isHittable)
            XCTAssertFalse(app.buttons["View History"].exists)
        }

        app.buttons["active-workout-template-review-\(action)-button"].tap()
        // The summary container identifier is inherited by its bottom buttons.
        let history = app.buttons["View History"]
        let didShowSummary = history.waitForExistence(timeout: 10)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Template choice after background - \(action)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(didShowSummary, app.debugDescription)
        history.tap()
        XCTAssertTrue(app.staticTexts["400 kg"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.staticTexts["50 kg x 8"].firstMatch.exists, app.debugDescription)
        let startTab = app.buttons["Start Workout"].firstMatch
        XCTAssertTrue(startTab.waitForExistence(timeout: 8))
        startTab.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        XCTAssertTrue(previewStart.waitForExistence(timeout: 4))
        let expectedSets = action == "apply" ? "2 working sets" : "1 working set"
        XCTAssertTrue(app.staticTexts[expectedSets].firstMatch.waitForExistence(timeout: 4))
    }

    @MainActor
    private func finishTemplateReviewFixture(in app: XCUIApplication) {
        let start = app.buttons["start-workout-template-start-button-review-fixture"]
        tapDropsetElement(start, in: app)

        let previewStart = app.buttons["template-preview-start-button"]
        XCTAssertTrue(previewStart.waitForExistence(timeout: 4))
        previewStart.tap()

        let expand = app.buttons["active-workout-exercise-ui-test-bench-expand-button"]
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        expand.tap()
        let setActions = app.buttons["workout-set-actions-button-0"].firstMatch
        tapDropsetElement(setActions, in: app)
        app.buttons["Insert below"].firstMatch.tap()

        let weight = app.textFields["workout-set-0-weight-field"]
        tapDropsetElement(weight, in: app)
        weight.typeText("50")
        let reps = app.textFields["workout-set-0-reps-field"]
        tapDropsetElement(reps, in: app)
        reps.typeText("8")
        tapDropsetElement(app.buttons["workout-set-0-completion-button"], in: app)

        let finish = app.buttons["active-workout-finish-button"]
        XCTAssertTrue(finish.waitForExistence(timeout: 4))
        finish.tap()
        let confirm = app.buttons["Finish Anyway"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
    }

    @MainActor
    private func launchLocalApp(additionalArguments: [String] = [], environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "UITEST_SKIP_SPLASH",
            "UITEST_IN_MEMORY_STORE",
            "UITEST_RESET_ACTIVE_WORKOUT_SNAPSHOT",
        ] + additionalArguments
        app.launchEnvironment = environment
        app.launch()

        let continueLocally = app.buttons["Continue Locally"].firstMatch
        XCTAssertTrue(continueLocally.waitForExistence(timeout: 8))
        continueLocally.tap()
        return app
    }

    @MainActor
    func testExerciseCatalogHidesIndexRailAtAccessibilityTextSize() {
        let app = launchLocalApp(additionalArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        openExercisesTab(in: app)
        XCTAssertTrue(app.textFields["exercises-search-field"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@",
            "exercises-index-rail-")).count, 0)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Accessible exercise catalog without overlapping index letters"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func openTrainingJourneyFromProgress(in app: XCUIApplication) {
        openProgressTab(in: app)
        let entry = app.buttons["training-journey-entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        for _ in 0..<8 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable, app.debugDescription)
        entry.tap()
    }

    @MainActor
    private func openProgressTab(in app: XCUIApplication) {
        // iPad's native tab bar pages its labels at large text sizes. The hidden
        // Progress tab can otherwise share a frame with the visible search tab.
        let nextPage = app.buttons["Next Page"].firstMatch
        if nextPage.exists { nextPage.tap() }
        let tab = app.buttons["Progress"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        tab.tap()
    }

    @MainActor
    private func openExercisesTab(in app: XCUIApplication) {
        let tab = app.buttons["Exercises"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        tab.tap()
    }
}
