import MuscleMap
import SwiftUI

extension ExerciseBodyMapRegion {
    var muscleMapMuscle: Muscle? {
        Muscle(rawValue: rawValue)
    }
}

extension Muscle {
    var bodyMapHighlightRegions: [Muscle] {
        // MuscleMap draws the cuff separately from the rest of the upper back.
        self == .upperBack ? [self, .rotatorCuff] : [self]
    }
}

extension BodyView {
    func highlightCatalogRegions(_ opacities: [ExerciseBodyMapRegion: Double]) -> BodyView {
        opacities.reduce(self) { body, entry in
            let (region, opacity) = entry
            guard let muscle = region.muscleMapMuscle else { return body }

            var layerOpacity = opacity
            if region == .rhomboids, let trapeziusOpacity = opacities[.trapezius] {
                // MuscleMap overlays the rhomboids on the trapezius. Tint the overlap
                // only enough to reach the stronger of the two highlights.
                guard opacity > trapeziusOpacity else { return body }
                layerOpacity = (opacity - trapeziusOpacity) / (1 - trapeziusOpacity)
            }
            return body.highlight(muscle.bodyMapHighlightRegions, color: WGJTheme.accentBlue, opacity: layerOpacity)
        }
    }

    func highlightHeatmap(_ entries: [WorkoutMuscleHeatmapEntry]) -> BodyView {
        let opacities = Dictionary(entries.map { ($0.region, 0.22 + 0.68 * $0.intensity) }, uniquingKeysWith: max)
        return highlightCatalogRegions(opacities)
    }
}

extension ExerciseBodyMapRegionMapper {
    static func accessibleFilters(
        on side: BodySide,
        availableMuscles: [ExerciseBodyMapFilterOption]
    ) -> [ExerciseBodyMapFilterOption] {
        availableMuscles.filter { option in
            selectedMuscles(for: option.id).contains { $0.isDrawable(gender: .male, side: side) }
        }
    }

    static func selectedMuscles(for muscleID: Int?) -> Set<Muscle> {
        guard let muscleID else { return [] }

        let regions = highlightSpec(primaryMuscleIDs: [muscleID], secondaryMuscleIDs: []).primaryRegions
        let muscles = regions.compactMap(\.muscleMapMuscle)
        let subgroups = muscles.flatMap(\.subGroups).filter { subgroup in
            // Catalog regions such as adductors have their own filter selection.
            ExerciseBodyMapRegion(rawValue: subgroup.rawValue) == nil
        }
        return Set(muscles.flatMap(\.bodyMapHighlightRegions) + subgroups)
    }

    static func catalogMuscleID(
        for hit: Muscle,
        selectedMuscles: Set<Muscle>,
        availableMuscles: [ExerciseBodyMapFilterOption]
    ) -> Int? {
        let muscle: Muscle
        switch hit {
        case .rotatorCuff:
            muscle = .upperBack
        case .rhomboids where !selectedMuscles.contains(.rhomboids):
            // An unselected rhomboid still receives taps over the visible trapezius.
            muscle = .trapezius
        default:
            muscle = hit
        }
        return catalogMuscleID(
            muscleMapRawValue: muscle.rawValue,
            parentMuscleMapRawValue: muscle.parentGroup?.rawValue,
            availableMuscles: availableMuscles
        )
    }
}
