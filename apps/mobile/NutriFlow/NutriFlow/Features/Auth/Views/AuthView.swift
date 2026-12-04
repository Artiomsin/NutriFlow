
import SwiftUI
import AuthenticationServices

struct AuthView: View {

    @Bindable var viewModel: AuthViewModel

    @State private var isLogin = true
    @FocusState private var focusedField: AuthFormView.Field?

    @State private var lastEmailChange: Date?
    @State private var lastPasswordChange: Date?
    @State private var autoLoginTriggered = false

    private var focusableFields: [AuthFormView.Field] {
        isLogin
            ? [.email, .password]
            : [.email, .password, .firstName, .lastName]
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                AuthHeaderView(isLogin: isLogin)

                authenticationControls
            }
            .dismissKeyboardOnTap(focus: $focusedField)
            .padding(.horizontal, 20)
            .padding(.top, 80)
            .frame(maxWidth: 360)
            .frame(maxWidth: .infinity)
        }
        .background(
            AppColors.background
                .ignoresSafeArea()
        )
        .scrollDismissesKeyboard(.interactively)
        .onDisappear { focusedField = nil }
        .onChange(of: viewModel.email) { _, _ in
            viewModel.clearFieldError("email")
            lastEmailChange = Date()
            checkAutofillLogin()
        }
        .onChange(of: viewModel.password) { _, _ in
            viewModel.clearFieldError("password")
            lastPasswordChange = Date()
            checkAutofillLogin()
        }
        .onChange(of: viewModel.firstName) { _, _ in
            viewModel.clearFieldError("firstName")
        }
        .onChange(of: viewModel.lastName) { _, _ in
            viewModel.clearFieldError("lastName")
        }
        .onAppear {
            viewModel.onAppear()
        }
    }

    private var authenticationControls: some View {
        VStack(spacing: 16) {
            AuthFormView(
                viewModel: viewModel,
                isLogin: isLogin,
                fields: focusableFields,
                focusedField: $focusedField
            )
            .disabled(viewModel.isLoading)

            PrimaryButton(
                title: isLogin ? "Sign in" : "Create account",
                isLoading: viewModel.isLoading
            ) {
                focusedField = nil

                Task {
                    if isLogin {
                        await viewModel.login()
                    } else {
                        await viewModel.register()
                    }
                }
            }

            if isLogin {
                GoogleAuthButton(isLoading: viewModel.isLoading) {
                    focusedField = nil

                    Task {
                        await viewModel.signInWithGoogle()
                    }
                }

                appleSignInButton
            }

            Button {
                switchMode()
            } label: {
                Text(
                    isLogin
                        ? "No account? Register"
                        : "Already have account? Sign in"
                )
                .font(.footnote)
                .foregroundColor(AppColors.textSecondary)
            }
            .disabled(viewModel.isLoading)

            if case .error(let appError, let operation) = viewModel.state,
               viewModel.fieldErrors.isEmpty {
                if operation == .apple {
                    ErrorView(error: appError)
                } else {
                    ErrorView(error: appError) {
                        focusedField = nil

                        Task {
                            await viewModel.retry(operation)
                        }
                    }
                }
            }
        }
        .padding(16)
        .appGlassSurface(level: .raised)
    }

    private var appleSignInButton: some View {
        SignInWithAppleButton(.signIn) { request in
            request.requestedScopes = [.fullName, .email]

        } onCompletion: { result in
            switch result {

            case .success(let authorization):
                guard
                    let credential = authorization.credential
                        as? ASAuthorizationAppleIDCredential,
                    let tokenData = credential.identityToken,
                    let identityToken = String(
                        data: tokenData,
                        encoding: .utf8
                    )
                else {
                    viewModel.handleMissingAppleToken()
                    return
                }

                focusedField = nil

                Task {
                    await viewModel.signInWithApple(
                        identityToken: identityToken,
                        firstName: credential.fullName?.givenName,
                        lastName: credential.fullName?.familyName
                    )
                }

            case .failure(let error):
                viewModel.handleAppleAuthorizationError(error)
            }
        }
        .signInWithAppleButtonStyle(.black)
        .frame(height: AppSpacing.buttonHeight)
        .disabled(viewModel.isLoading)
        .clipShape(
            RoundedRectangle(cornerRadius: AppRadius.medium)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.medium)
                .stroke(Color.white.opacity(0.8), lineWidth: 1)
        }
    }

    private func switchMode() {
        focusedField = nil

        isLogin.toggle()

        viewModel.fieldErrors.removeAll()

        lastEmailChange = nil
        lastPasswordChange = nil
        autoLoginTriggered = false
    }

    private func checkAutofillLogin() {
        guard
            isLogin,
            !autoLoginTriggered,
            viewModel.state != .loading,
            viewModel.email.contains("@"),
            viewModel.password.count > 1,
            let emailDate = lastEmailChange,
            let passwordDate = lastPasswordChange,
            abs(
                emailDate.timeIntervalSince(passwordDate)
            ) < 0.5
        else {
            return
        }

        autoLoginTriggered = true
        focusedField = nil

        Task {
            await viewModel.login()
        }
    }
}

#Preview("AuthView") {
    AuthViewPreview()
}

private struct AuthViewPreview: View {
    private let container: AppDependencyContainer
    @State private var coordinator: AppCoordinator

    init() {
        let container = AppDependencyContainer()
        self.container = container
        _coordinator = State(initialValue: AppCoordinator(container: container))
    }

    var body: some View {
        let viewModel = AuthViewModel(
            authService: MockAuthService(),
            googleSignInService: container.googleSignInService,
            coordinator: coordinator
        )

        AuthView(viewModel: viewModel)
    }
}

