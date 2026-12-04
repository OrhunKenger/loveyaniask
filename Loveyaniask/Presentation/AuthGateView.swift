//
//  AuthGateView.swift
//  Loveyaniask
//
//  Uygulamanın "kapısı": giriş yapılmadıysa splash/profil seçimi,
//  giriş yapıldıysa ana uygulamayı (RootView) gösterir.
//

import SwiftUI

struct AuthGateView: View {
    let dependencies: AppDependencies

    @State private var auth: AuthViewModel

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        _auth = State(initialValue: dependencies.makeAuthViewModel())
    }

    var body: some View {
        Group {
            if let user = auth.currentUser {
                RootView(dependencies: dependencies, currentUser: user, onSignOut: { auth.signOut() })
            } else {
                switch auth.stage {
                case .splash:
                    SplashView { auth.finishSplash() }
                case .selectProfile:
                    LoginView { auth.select($0) }
                        .disabled(auth.isSubmitting)
                        .overlay {
                            if auth.isSubmitting {
                                ProgressView().tint(AppColors.primary).controlSize(.large)
                            }
                        }
                }
            }
        }
        .animation(.easeInOut, value: auth.stage)
        .animation(.easeInOut, value: auth.currentUser)
        .alert(
            "Giriş",
            isPresented: Binding(
                get: { auth.errorMessage != nil },
                set: { if !$0 { auth.errorMessage = nil } }
            )
        ) {
            Button("Tamam", role: .cancel) {}
        } message: {
            Text(auth.errorMessage ?? "")
        }
    }
}
