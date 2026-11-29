import MuscleMap
import SwiftUI

struct ExerciseBodyMapSection: View {
    let primaryMuscleIDs: Set<Int>
    let secondaryMuscleIDs: Set<Int>
    var showsTitle = true

    private var highlightOpacities: [ExerciseBodyMapRegion: Double] {
        let spec = ExerciseBodyMapRegionMapper.highlightSpec(
            primaryMuscleIDs: primaryMuscleIDs,
            secondaryMuscleIDs: secondaryMuscleIDs
        )
        let primary = spec.primaryRegions.map { ($0, 0.88) }
        let secondary = spec.secondaryRegions.map { ($0, 0.28) }
        return Dictionary(uniqueKeysWithValues: primary + secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsTitle {
                Text("Muscle map")
                    .font(.headline)
                    .foregroundStyle(WGJTheme.textPrimary)
            }

            HStack(spacing: 12) {
                bodyMap(side: .front, label: "Front")
                bodyMap(side: .back, label: "Back")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exercise-body-map-section")
    }

    private func bodyMap(side: BodySide, label: String) -> some View {
        VStack(spacing: 8) {
            configuredBody(side: side)
                .frame(height: 210)
                .padding(.vertical, 10)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(WGJTheme.field.opacity(0.82))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(WGJTheme.outline.opacity(0.35), lineWidth: 1)
                        }
                )
                .accessibilityLabel("\(label) muscle map")

            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(WGJTheme.textSecondary)
        }
    }

    private func configuredBody(side: BodySide) -> BodyView {
        BodyView(gender: .male, side: side, style: .wgjExerciseDetail)
            .highlightCatalogRegions(highlightOpacities)
    }
}
private extension BodyViewStyle {
    static var wgjExerciseDetail: BodyViewStyle {
        BodyViewStyle(
            defaultFillColor: WGJTheme.cardElevated.opacity(0.95),
            strokeColor: WGJTheme.outline.opacity(0.45),
            strokeWidth: 0.55,
            selectionColor: WGJTheme.accentBlue,
            selectionStrokeColor: WGJTheme.accentBlue.opacity(0.95),
            selectionStrokeWidth: 1.25,
            headColor: WGJTheme.cardElevated.opacity(0.95),
            hairColor: WGJTheme.textSecondary.opacity(0.45)
        )
    }
}
