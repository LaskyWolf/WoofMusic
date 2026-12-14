//
//  LoginSheet.swift
//  Trop
//

import SwiftUI

/// The Google sign-in web sheet, driven by `AccountState.shared`.
private struct LoginSheetHost: ViewModifier {
    @Bindable var state = AccountState.shared

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $state.isLoginSheetPresented, onDismiss: { state.loginModel.isAddingAccount = false }) {
                NavigationStack {
                    LoginWebView(model: state.loginModel)
                        .ignoresSafeArea()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { state.isLoginSheetPresented = false }
                            }
                        }
                }
            }
    }
}

extension View {
    func loginSheet() -> some View {
        modifier(LoginSheetHost())
    }
}
