import SwiftUI

/// "So arbeitet Blitztext": which model does what, as it is set up right now.
struct PipelineOverviewSection: View {
    @Bindable var appState: AppState

    var body: some View {
        SettingsSection(title: "So arbeitet Blitztext") {
            speechRecognition
            row(
                step: "2",
                title: "KI-Modi (Blitztext+, $%&!, :))",
                model: aiModel,
                detail: aiDetail,
                ready: appState.canRewrite
            )
        }
    }

    private var speechRecognition: some View {
        let shortcut = appState.hotkeyLabel(for: .tapTalk)
        let usesGemini = appState.appSettings.useGeminiForBlitztextShortcut
        let ready = usesGemini ? appState.isGeminiTranscriptionKeyAvailable : appState.selectedLocalModelIsInstalled

        return VStack(alignment: .leading, spacing: 6) {
            row(
                step: "1",
                title: "Spracherkennung mit \(shortcut)",
                model: usesGemini ? GeminiTranscriptionService.displayName : appState.selectedLocalModelDisplayName,
                detail: speechRecognitionDetail(usesGemini: usesGemini, ready: ready),
                ready: ready
            )
            VStack(alignment: .leading, spacing: 2) {
                if usesGemini {
                    Text("Für lokale Diktate: \(appState.selectedLocalModelDisplayName)")
                }
                if let receipt = appState.lastShortcutTranscription {
                    let time = receipt.completedAt.formatted(
                        .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "de_DE"))
                    )
                    Text("Letztes erfolgreiches Diktat mit \(shortcut)")
                    Text("\(receipt.provider) um \(time) Uhr")
                        .font(.ui(12, .semibold))
                        .foregroundStyle(.primary)
                } else {
                    Text("Nach deinem nächsten erfolgreichen Diktat mit \(shortcut) siehst du hier den verwendeten Dienst.")
                }
            }
            .font(.ui(12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 30)
        }
    }

    private func speechRecognitionDetail(usesGemini: Bool, ready: Bool) -> String {
        if usesGemini {
            return ready
                ? "Gemini-Schlüssel verfügbar. Nach der Aufnahme geht das Audio an Google."
                : "Gemini-Schlüssel unter Modelle freigeben. Danach geht das Audio am Ende der Aufnahme an Google."
        }
        return ready ? "Lokale Spracherkennung auf diesem Mac." : "Unter Modelle ein lokales Sprachmodell laden."
    }

    private var runsLocally: Bool {
        TextRewriter.runsLocally(engine: appState.appSettings.rewriteEngine)
    }

    private var aiModel: String {
        if runsLocally { return "Apple Intelligence" }
        if let provider = appState.providerInUse { return provider }
        return "Nicht eingerichtet"
    }

    private var aiDetail: String {
        if runsLocally {
            return "Lokal auf diesem Mac, ohne Internet."
        }
        if appState.providerInUse != nil {
            // Must match the setting: with cursor context on, that text goes along too.
            return appState.appSettings.aiSeesFieldContext
                ? "Zum Umformulieren erhält der Anbieter den erkannten Text und den Text am Cursor."
                : "Zum Umformulieren erhält der Anbieter den erkannten Text."
        }
        return "Apple Intelligence einschalten oder unter Modelle einen Modell-Anbieter mit API-Key hinterlegen. Wortgenaues Diktieren geht auch ohne."
    }

    private func row(step: String, title: String, model: String, detail: String, ready: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(step)
                .font(.ui(10.5, .bold))
                .foregroundStyle(BlitztextTheme.accent)
                .frame(width: 20, height: 20)
                .background(Circle().fill(BlitztextTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.ui(12))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.ui(12))
                        .foregroundStyle(ready ? BlitztextTheme.ready : BlitztextTheme.danger)
                    Text(model)
                        .font(.ui(12.5, .semibold))
                }
                Text(detail)
                    .font(.ui(12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
