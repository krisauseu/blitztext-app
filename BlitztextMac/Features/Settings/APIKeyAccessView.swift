import SwiftUI

struct APIKeyAccessView: View {
    let provider: AIProvider
    let appState: AppState

    @State private var isRequesting = false
    @State private var authorizationFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button(provider == .gemini ? "Gemini-Schlüssel freigeben" : "API-Schlüssel freigeben", action: authorize)
                    .buttonStyle(SubtleButtonStyle())
                    .disabled(isRequesting)
                if isRequesting {
                    ProgressView().controlSize(.small)
                }
            }
            Text("Im macOS-Dialog kannst du das Passwort des Schlüsselbunds „Anmeldung“ eingeben und „Immer erlauben“ wählen. So kann Blitztext den hinterlegten Schlüssel künftig verwenden.")
                .foregroundStyle(.secondary)
            if authorizationFailed {
                Text("Die Freigabe ist noch offen. Falls du noch keinen Schlüssel hinterlegt hast, kannst du ihn unter „Modell-Anbieter“ speichern.")
                    .foregroundStyle(BlitztextTheme.danger)
            }
        }
        .font(.ui(12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func authorize() {
        isRequesting = true
        authorizationFailed = false
        let provider = provider
        Task { @MainActor in
            let allowed = await Task.detached {
                APIKeyStore.authorize(provider)
            }.value
            authorizationFailed = !allowed
            isRequesting = false
            appState.aiKeyRevision += 1
        }
    }
}
