import SwiftUI

struct PrimaryButton: View {
    let title: LocalizedStringResource
    let isLoading: Bool
    let action: () -> Void

    init(
        title: LocalizedStringResource,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(AppColors.accentOnPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: AppSpacing.buttonHeight)
                .background(AppColors.accent)
                .clipShape(.rect(cornerRadius: AppRadius.medium))
        }
        .disabled(isLoading)
    }
}
