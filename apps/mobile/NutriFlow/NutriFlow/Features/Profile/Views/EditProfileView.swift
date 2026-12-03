import SwiftUI

struct EditProfileView: View {

    @Bindable var viewModel: ProfileViewModel

    @Environment(\.dismiss) private var dismiss

    private enum Field: Hashable {
        case email
        case firstName
        case lastName
        case height
        case age
    }

    @FocusState private var focusedField: Field?

    private var focusableFields: [Field] {
        [.email, .firstName, .lastName, .height, .age]
    }

    var body: some View {

        ZStack {

            AppColors.background
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {

                VStack(spacing: 20) {

                    AppTextField(
                        title: "Email",
                        text: $viewModel.email,
                        keyboardType: .emailAddress,
                        textContentType: .emailAddress,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .email,
                        errorMessage: viewModel.fieldErrors["email"],
                        onSubmit: {
                            keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                        }
                    )

                    AppTextField(
                        title: "First Name",
                        text: $viewModel.firstName,
                        textContentType: .givenName,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .firstName,
                        errorMessage: viewModel.fieldErrors["firstName"],
                        onSubmit: {
                            keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                        }
                    )

                    AppTextField(
                        title: "Last Name",
                        text: $viewModel.lastName,
                        textContentType: .familyName,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .lastName,
                        errorMessage: viewModel.fieldErrors["lastName"],
                        onSubmit: {
                            keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                        }
                    )

                    AppTextField(
                        title: "Height (\(UnitConversion.heightUnitLabel(preferred: viewModel.preferredUnits)))",
                        text: $viewModel.height,
                        keyboardType: .decimalPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .height,
                        errorMessage: viewModel.fieldErrors["height"],
                        onSubmit: {
                            keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                        }
                    )

                    AppTextField(
                        title: "Age",
                        text: $viewModel.age,
                        keyboardType: .numberPad,
                        submitLabel: .return,
                        focus: $focusedField,
                        focusValue: .age,
                        errorMessage: viewModel.fieldErrors["age"],
                        onSubmit: {
                            keyboardSubmitFocus(in: focusableFields, focus: $focusedField)
                        }
                    )

                    personalDetailsSection

                    if let saveError = viewModel.saveError,
                       viewModel.fieldErrors.isEmpty {
                        ErrorView(
                            error: saveError,
                            onRetry: { Task { await viewModel.saveAll() } }
                        )
                    }

                    PrimaryButton(title: "Save") {

                        focusedField = nil

                        Task {
                            await viewModel.saveAll()
                            if viewModel.saveError == nil,
                               viewModel.fieldErrors.isEmpty {
                                dismiss()
                            }
                        }
                    }
                    .disabled(viewModel.state.isSaving)
                    .padding(.top, 10)
                }
                .padding(20)
                .dismissKeyboardOnTap(focus: $focusedField)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Edit Profile")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { focusedField = nil }
        .onChange(of: viewModel.email) { _, _ in
            viewModel.clearFieldError("email")
        }
        .onChange(of: viewModel.firstName) { _, _ in
            viewModel.clearFieldError("firstName")
        }
        .onChange(of: viewModel.lastName) { _, _ in
            viewModel.clearFieldError("lastName")
        }
        .onChange(of: viewModel.height) { _, _ in
            viewModel.clearFieldError("height")
        }
        .onChange(of: viewModel.age) { _, _ in
            viewModel.clearFieldError("age")
        }
        .onChange(of: viewModel.activityLevel) { _, _ in
            viewModel.clearFieldError("activityLevel")
        }
        .onAppear { viewModel.trackScreen("edit_profile") }
    }

    @ViewBuilder
    private var activityChoices: some View {
        ForEach(ActivityLevel.allCases, id: \.self) { level in
            SelectableChip(
                title: level.displayName,
                isSelected: viewModel.activityLevel == level
            ) {
                focusedField = nil
                viewModel.activityLevel = level
            }
        }
    }

    private var personalDetailsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Gender")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        genderChoices
                    }

                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        alignment: .leading,
                        spacing: 10
                    ) {
                        genderChoices
                    }
                }

                if let genderError = viewModel.fieldErrors["gender"] {
                    Text(genderError)
                        .font(.caption)
                        .foregroundStyle(AppColors.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider().opacity(0.35)

            VStack(alignment: .leading, spacing: 10) {
                Text("Typical daily activity")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)

                Text("Used to calculate your daily energy needs.")
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        activityChoices
                    }

                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        alignment: .leading,
                        spacing: 10
                    ) {
                        activityChoices
                    }
                }

                if let activityError = viewModel.fieldErrors["activityLevel"] {
                    Text(activityError)
                        .font(.caption)
                        .foregroundStyle(AppColors.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .appGlassSurface()
    }

    @ViewBuilder
    private var genderChoices: some View {
        ForEach(Gender.allCases, id: \.self) { gender in
            SelectableChip(
                title: gender.displayName,
                isSelected: viewModel.gender == gender
            ) {
                focusedField = nil
                viewModel.gender = gender
                viewModel.clearFieldError("gender")
            }
        }
    }

}

#Preview("Edit Profile") {

    let container = AppDependencyContainer()

    let coordinator = AppCoordinator(
        container: container
    )

    let viewModel = ProfileViewModel(
        coordinator: coordinator,
        authService: MockAuthService(),
        profileService: MockProfileService(),
        userService: MockUserService()
    )

    NavigationStack {

        EditProfileView(
            viewModel: viewModel
        )
        .task {
            await viewModel.loadData()
        }
    }
   // .preferredColorScheme(.dark)
}
