//
//  AddSourceView.swift
//  Cydia
//

import SwiftUI

struct AddSourceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var address = ""
    @State private var isAdding = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    private struct Suggestion: Identifiable {
        var id: String { name }
        var name: String
        var url: String
    }

    private let suggestions = [
        Suggestion(name: "Chariz", url: "https://repo.chariz.com/"),
        Suggestion(name: "Havoc", url: "https://havoc.app/"),
        Suggestion(name: "ElleKit", url: "https://ellekit.space/"),
        Suggestion(name: "BigBoss", url: "https://apt.thebigboss.org/repofiles/cydia/")
    ]

    var body: some View {
        CompatNavigationStack {
            Form {
                Section {
                    TextField("https://repo.example.com/", text: $address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($isFocused)
                } header: {
                    Text("Repository URL")
                } footer: {
                    Text("Cydia reads the repository's Release file and the package index it publishes.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)
                    }
                }

                Section("Known Repositories") {
                    ForEach(suggestions) { suggestion in
                        Button {
                            address = suggestion.url
                        } label: {
                            HStack {
                                Text(suggestion.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(suggestion.url.replacingOccurrences(of: "https://", with: ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add Source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        add()
                    } label: {
                        if isAdding {
                            ProgressView()
                        } else {
                            Text("Add")
                        }
                    }
                    .disabled(isAdding || address.trimmed.isEmpty)
                }
            }
            .onAppear {
                isFocused = true
            }
        }
    }

    private func add() {
        isAdding = true
        errorMessage = nil
        Task {
            do {
                _ = try await model.addSource(address)
                isAdding = false
                dismiss()
            } catch {
                isAdding = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
