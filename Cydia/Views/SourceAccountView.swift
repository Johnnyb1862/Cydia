//
//  SourceAccountView.swift
//  Cydia
//

import SwiftUI

/// The account Cydia keeps on one repository. Signing in happens on the
/// repository's own web page, so no account API has to be built in.
struct SourceAccountView: View {
    let source: RepoSource

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var isSigningIn = false

    private var account: RepoAccount? {
        model.account(for: source.id)
    }

    var body: some View {
        CompatNavigationStack {
            Form {
                if let account {
                    Section {
                        InfoRow(title: "Signed in to", value: source.name)
                        if !account.cookies.isEmpty {
                            InfoRow(
                                title: "Session",
                                value: "\(account.cookies.count) cookie\(account.cookies.count == 1 ? "" : "s") kept"
                            )
                        }
                        Button("Sign Out", role: .destructive) {
                            model.signOut(of: source)
                        }
                    } footer: {
                        Text("Buying a package opens \(source.name)'s own web page with this session, and the download joins the queue.")
                    }
                } else {
                    Section {
                        Button {
                            isSigningIn = true
                        } label: {
                            Label("Sign In on the Web", systemImage: "safari")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    } footer: {
                        Text("Cydia opens \(source.displayHost)'s own account page in a web sheet. Sign in there, tap Done, and Cydia keeps the session it left — no account API needed.")
                    }
                }
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $isSigningIn) {
                WebSignInView(source: source) { cookies in
                    model.signIn(to: source, cookies: cookies)
                }
            }
        }
    }
}
