import SwiftUI

// MARK: - WorkerSecretsView

// The Worker's "Variables and Secrets" page. The list, editor and delete
// confirmation are the shared ones in VariablesAndSecretsViews.swift, the
// same as on Pages; what is Worker-specific is only the data source and the
// note explaining that these values exist at runtime.

struct WorkerSecretsView: View {
    let accountId: String
    let scriptName: String
    @StateObject private var viewModel: WorkerSecretsViewModel
    @State private var searchText = ""
    @State private var showingAddSheet = false
    @State private var itemToEdit: VariableOrSecretItem?
    @State private var itemToDelete: VariableOrSecretItem?

    init(accountId: String, scriptName: String) {
        self.accountId = accountId
        self.scriptName = scriptName
        _viewModel = StateObject(wrappedValue: WorkerSecretsViewModel(accountId: accountId, scriptName: scriptName))
    }

    private var variables: [VariableOrSecretItem] {
        viewModel.plainVariables.map {
            VariableOrSecretItem(name: $0.name, value: $0.text, isSecret: false)
        }
    }

    private var secrets: [VariableOrSecretItem] {
        viewModel.secrets.map {
            VariableOrSecretItem(name: $0.name, value: nil, isSecret: true)
        }
    }

    var body: some View {
        VariablesAndSecretsList(
            variables: variables,
            secrets: secrets,
            searchText: $searchText,
            isLoading: viewModel.isLoading,
            hasFetchedData: viewModel.hasFetchedData,
            errorMessage: viewModel.errorMessage,
            emptyDescription: "Add a variable or secret to use it in your Worker.",
            note: "Available to your Worker at runtime. Build variables are configured separately in Workers Builds.",
            onAdd: { showingAddSheet = true },
            onEdit: { itemToEdit = $0 },
            onDelete: { itemToDelete = $0 },
            onRetry: { Task { await viewModel.fetchSecrets() } },
            onRefresh: { await viewModel.fetchSecrets() }
        )
        .navigationTitle("Variables and Secrets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Variable or Secret")
                .disabled(!viewModel.hasFetchedData)
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            VariableOrSecretEditorSheet(
                existingNames: Set(variables.map(\.name) + secrets.map(\.name))
            ) { name, value, isSecret in
                try await viewModel.saveVariableOrSecret(
                    name: name, value: value, isSecret: isSecret, wasSecret: nil
                )
            }
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $itemToEdit) { item in
            VariableOrSecretEditorSheet(initialItem: item) { name, value, isSecret in
                try await viewModel.saveVariableOrSecret(
                    name: name, value: value, isSecret: isSecret, wasSecret: item.isSecret
                )
            }
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
        }
        .variableOrSecretDeleteConfirmation(item: $itemToDelete) { item in
            if item.isSecret {
                try await viewModel.deleteSecret(name: item.name)
            } else {
                try await viewModel.deletePlainVariable(name: item.name)
            }
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSecrets()
            }
        }
    }
}
