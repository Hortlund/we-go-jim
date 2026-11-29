import MuscleMap
import SwiftUI
import XCTest
@testable import WGJ

@MainActor
final class ExerciseBodyMapTests: XCTestCase {
    func testRearMapTapsResolveToTheVisibleCatalogRegion() {
        let options = [
            ExerciseBodyMapFilterOption(id: 4, name: "Back"),
            ExerciseBodyMapFilterOption(id: 12, name: "Traps"),
            ExerciseBodyMapFilterOption(id: 13, name: "Adductors"),
        ]
        let backSelection = ExerciseBodyMapRegionMapper.selectedMuscles(for: 4)
        let trapsSelection = ExerciseBodyMapRegionMapper.selectedMuscles(for: 12)

        XCTAssertTrue(backSelection.contains(.rotatorCuff))
        XCTAssertEqual(ExerciseBodyMapRegionMapper.catalogMuscleID(
            for: .rotatorCuff, selectedMuscles: [], availableMuscles: options
        ), 4)
        XCTAssertEqual(ExerciseBodyMapRegionMapper.catalogMuscleID(
            for: .rhomboids, selectedMuscles: trapsSelection, availableMuscles: options
        ), 12)
        XCTAssertEqual(ExerciseBodyMapRegionMapper.catalogMuscleID(
            for: .rhomboids, selectedMuscles: backSelection, availableMuscles: options
        ), 4)
        XCTAssertEqual(ExerciseBodyMapRegionMapper.catalogMuscleID(
            for: .adductors, selectedMuscles: [], availableMuscles: options
        ), 13)
        XCTAssertFalse(ExerciseBodyMapRegionMapper.selectedMuscles(for: 6).contains(.adductors))
    }

    func testShoulderSelectionColorsTheRearDeltoid() throws {
        let body = BodyView(gender: .male, side: .back, style: BodyViewStyle(defaultFillColor: .black, selectionColor: .white))
            .selected(ExerciseBodyMapRegionMapper.selectedMuscles(for: 2))
            .showSubGroups()
        let image = try render(body)

        // An interior point of the rear deltoid in the 1.9.0 artwork.
        XCTAssertGreaterThan(try pixel(in: image, x: 112, y: 134)[0], 240)
    }

    func testAccessibleRearMapOffersDistinctBackAndTrapsFilters() {
        let back = ExerciseBodyMapFilterOption(id: 4, name: "Back")
        let traps = ExerciseBodyMapFilterOption(id: 12, name: "Traps")
        let abductor = ExerciseBodyMapFilterOption(id: 14, name: "Abductors")
        let options = [back, traps, abductor]

        XCTAssertEqual(ExerciseBodyMapRegionMapper.accessibleFilters(on: .back, availableMuscles: options), [back, traps])
        XCTAssertEqual(ExerciseBodyMapRegionMapper.accessibleFilters(on: .front, availableMuscles: options), [traps])
    }

    func testLowIntensityUpperBackUsesTheSameColorOnTheCuff() throws {
        let body = BodyView(gender: .male, side: .back, style: BodyViewStyle(defaultFillColor: .black))
            .highlightHeatmap([WorkoutMuscleHeatmapEntry(region: .upperBack, score: 0.15, intensity: 0.15)])
        let image = try render(body)

        let cuff = try pixel(in: image, x: 140, y: 134)
        let upperBack = try pixel(in: image, x: 142, y: 178)
        XCTAssertEqual(cuff, upperBack)
        XCTAssertEqual(Double(cuff[3]) / 255, 0.322, accuracy: 0.02)
    }

    func testOverlappingTrapsAndRhomboidsUseTheStrongerHighlight() throws {
        for (trapezius, rhomboids) in [(0.28, 0.28), (0.88, 0.28), (0.28, 0.88)] {
            let body = BodyView(gender: .male, side: .back, style: BodyViewStyle(defaultFillColor: .black))
                .highlightCatalogRegions([.trapezius: trapezius, .rhomboids: rhomboids])
            let image = try render(body)

            // Both paths cover this point. The overlap should match the stronger input.
            let overlap = try pixel(in: image, x: 170, y: 138)
            XCTAssertEqual(Double(overlap[3]) / 255, max(trapezius, rhomboids), accuracy: 0.02)
        }
    }

    private func render(_ body: BodyView) throws -> CGImage {
        // Half-scale MuscleMap rear view box, aligned to a full pixel width.
        let renderer = ImageRenderer(content: body.frame(width: 364, height: 640))
        renderer.scale = 1
        return try XCTUnwrap(renderer.cgImage)
    }

    private func pixel(in image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let sample = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var channels = [UInt8](repeating: 0, count: 4)
        try channels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return channels
    }
}
