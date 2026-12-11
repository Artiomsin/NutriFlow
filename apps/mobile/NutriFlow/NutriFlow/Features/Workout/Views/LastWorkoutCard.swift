//
//  LastWorkoutCard.swift
//  Nutriflow
//
//  Created by Artem on 05.09.2026.
//

import SwiftUI

struct LastWorkoutCard: View {
    @Environment(\.locale) private var locale
    @State private var prefsStore = PreferencesStore.shared

    let workout: HealthKitWorkout?
    let state: LastWorkoutState
    let healthAccessDenied: Bool
    let onTap: () -> Void
    let onRetry: () -> Void
    var weeklyWorkoutsGoal: Int? = nil
    var weeklyWorkoutMinutesGoal: Int? = nil
    var weekWorkoutsCount: Int = 0
    var weekWorkoutMinutes: Int = 0
    
    var body: some View {
        if healthAccessDenied {
            deniedPrompt
        } else if case .error(let error) = state, workout == nil {
            WorkoutLatestErrorNotice(error: error, onRetry: onRetry)
        } else if state == .loading, workout == nil {
            workoutSkeleton
                .appCardSurface(level: .prominent)
                .skeletonShimmer()
        } else {
            workoutContent
        }
    }

    private var workoutContent: some View {
        Button(action: onTap) {
            VStack(spacing: 12) {
                HStack(spacing: 16) {
                    Image(systemName: WorkoutFormatter.icon(for: workout?.workoutType ?? "Workout"))
                        .font(.title2)
                        .foregroundColor(AppColors.accent)
                        .frame(width: 44, height: 44)
                        .background(AppColors.accent.opacity(0.12))
                        .cornerRadius(AppRadius.medium)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(WorkoutFormatter.localizedType(workout?.workoutType ?? "Workouts", locale: locale))
                            .font(.headline)
                            .foregroundColor(AppColors.textPrimary)
                        if let workout {
                            Text(WorkoutFormatter.formattedDate(workout.startDate, locale: locale))
                                .font(.caption)
                                .foregroundColor(AppColors.textSecondary)
                        }
                    }

                    Spacer()

                    if let workout {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(WorkoutFormatter.formattedDuration(workout.durationSeconds, locale: locale))
                                .font(.footnote)
                                .foregroundColor(AppColors.textPrimary)
                            HStack(spacing: 10) {
                                if let kcal = workout.caloriesBurned {
                                    Text(UnitConversion.formatEnergy(kcal: kcal, preferred: prefsStore.preferredUnits, locale: locale))
                                        .foregroundColor(AppColors.textSecondary)
                                }
                                if let distance = workout.distanceMeters, distance > 0 {
                                    Text("\(UnitConversion.formatDistanceValueText(meters: distance, preferred: prefsStore.preferredUnits, locale: locale)) \(UnitConversion.formatDistanceUnit(preferred: prefsStore.preferredUnits, locale: locale))")
                                        .foregroundColor(AppColors.textSecondary)
                                }
                            }
                            .font(.caption)
                        }
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(AppColors.textSecondary)
                    }
                }

                if let goal = weeklyWorkoutsGoal, goal > 0 {
                    ActivityGoalRow(
                        icon: "figure.run",
                        label: "Workouts this week",
                        current: weekWorkoutsCount,
                        goal: goal,
                        color: .blue,
                        unit: "",
                       
                    )
                }
                if let goal = weeklyWorkoutMinutesGoal, goal > 0 {
                    ActivityGoalRow(
                        icon: "timer",
                        label: "Minutes this week",
                        current: weekWorkoutMinutes,
                        goal: goal,
                        color: .teal,
                        unit: UnitConversion.localizedUnitLabel("min", locale: locale),
        
                    )
                }

                HStack(spacing: 8) {
                    Label("Workout history", systemImage: "clock.arrow.circlepath")
                    Image(systemName: "arrow.right")
                }
                .font(.subheadline)
                .bold()
                .foregroundStyle(AppColors.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(AppColors.accent.opacity(0.12), in: Capsule())
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens workout history")
        .padding()
        .frame(maxWidth: .infinity)
        .appCardSurface(level: .prominent)
    }

    
    private var workoutSkeleton: some View {
        VStack(spacing: 12) {
            // Workout header
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(AppColors.textSecondary.opacity(0.12))
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 4) {
                    skeletonPlaceholder(width: 105, height: 17)
                    skeletonPlaceholder(width: 125, height: 12)
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 6) {
                    skeletonPlaceholder(width: 58, height: 14)

                    HStack(spacing: 10) {
                        skeletonPlaceholder(width: 48, height: 11)
                        skeletonPlaceholder(width: 45, height: 11)
                    }
                }
            }

            if let goal = weeklyWorkoutsGoal, goal > 0 {
                activityGoalSkeleton
            }

            if let goal = weeklyWorkoutMinutesGoal, goal > 0 {
                activityGoalSkeleton
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading workout data")
    }

    private var activityGoalSkeleton: some View {
        HStack(spacing: 10) {
            // Progress column: 46 × 70
            ZStack(alignment: .bottom) {
                RoundedRectangle(
                    cornerRadius: 15,
                    style: .continuous
                )
                .fill(AppColors.textSecondary.opacity(0.10))
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 15,
                        style: .continuous
                    )
                    .strokeBorder(
                        AppColors.textSecondary.opacity(0.10),
                        lineWidth: 1.2
                    )
                }

                RoundedRectangle(
                    cornerRadius: 15,
                    style: .continuous
                )
                .fill(AppColors.textSecondary.opacity(0.14))
                .frame(height: 35)

                Circle()
                    .fill(AppColors.textSecondary.opacity(0.18))
                    .frame(width: 17, height: 17)
                    .padding(.bottom, 7)
            }
            .frame(width: 46, height: 70)

            // Goal information
            VStack(alignment: .leading, spacing: 3) {
                skeletonPlaceholder(width: 65, height: 12)
                skeletonPlaceholder(width: 115, height: 14)
                skeletonPlaceholder(width: 55, height: 24)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(
                cornerRadius: 17,
                style: .continuous
            )
            .fill(AppColors.textSecondary.opacity(0.06))
        }
        .overlay {
            RoundedRectangle(
                cornerRadius: 17,
                style: .continuous
            )
            .stroke(
                AppColors.textSecondary.opacity(0.08),
                lineWidth: 0.8
            )
        }
    }

    private func skeletonPlaceholder(
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(AppColors.textSecondary.opacity(0.12))
            .frame(width: width, height: height)
    }
    
    
    private var deniedPrompt: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "heart.slash")
                    .foregroundColor(AppColors.textSecondary)
                Text("No workout data is available")
                    .font(.footnote)
                    .foregroundColor(AppColors.textSecondary)
            }
            Text("Check access in the Health app:\n\(HealthKitAccess.permissionPath)")
                .font(.caption2)
                .foregroundColor(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .appCardSurface()
    }
}

private struct WorkoutLatestErrorNotice: View {
    let error: AppError
    let onRetry: () -> Void

    var body: some View {
        if error == .unknown {
            VStack(alignment: .leading, spacing: 8) {
                Text("Couldn’t load the latest workout from Apple Health.")
                    .font(.footnote)
                    .foregroundColor(AppColors.textSecondary)
                Button("Try again", action: onRetry)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppColors.accent)
                    .buttonStyle(.plain)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .appCardSurface()
        } else {
            ErrorView(error: error, onRetry: onRetry)
        }
    }
}

#Preview {
    LastWorkoutCard(
        workout: HealthKitWorkout(
            id: UUID(),
            workoutType: "Running",
            startDate: Date(),
            endDate: Date().addingTimeInterval(2520),
            durationSeconds: 2520,
            caloriesBurned: 386,
            distanceMeters: 5200
        ),
        state: .loaded,
        healthAccessDenied: false,
        onTap: {},
        onRetry: {},
        weeklyWorkoutsGoal: 5,
        weeklyWorkoutMinutesGoal: 150,
        weekWorkoutsCount: 3,
        weekWorkoutMinutes: 95
    )
    .padding()
    .background(AppColors.background)
    .preferredColorScheme(.dark)
}

#Preview("Loading") {
    LastWorkoutCard(
        workout: nil,
        state: .loading,
        healthAccessDenied: false,
        onTap: {},
        onRetry: {},
        weeklyWorkoutsGoal: 5,
        weeklyWorkoutMinutesGoal: 150,
        weekWorkoutsCount: 0,
        weekWorkoutMinutes: 0
    )
    .padding()
    .background(AppColors.background)
    .preferredColorScheme(.dark)
}
