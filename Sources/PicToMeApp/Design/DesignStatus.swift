import AppKit
import ImageEngine
import RenameEngine
import SwiftUI

/// Linke Seite der Statusleiste: Maße, Fortschritt und Ergebnis.
struct DesignStatus: View {
    let model: ImageModel
    let plan: RenamePlan?

    var body: some View {
        if let batch = model.batch {
            batchStatus(batch)
        } else if model.isLoading || model.isSaving {
            ProgressView().controlSize(.small)
            Text(model.isSaving ? loc("Wird gespeichert …", "Saving…") : loc("Wird geladen …", "Loading…"))
        } else if let file = model.savedFile {
            SavedStatus(file: file) { model.savedFile = nil }
        } else if let loaded = model.loaded, let output = model.outputSize {
            Text(verbatim: "\(loc("Original", "Original")) \(text(loaded.size))").monospacedDigit()
            if output != loaded.size {
                Image(systemName: "arrow.right").accessibilityLabel(loc("wird zu", "becomes"))
                Text(verbatim: text(output)).monospacedDigit()
            }
        }
    }

    private func text(_ size: PixelSize) -> String { "\(size.width) × \(size.height) px" }

    @ViewBuilder private func batchStatus(_ batch: BatchModel) -> some View {
        if batch.isRunning, batch.movesOriginals {
            // Umbenennen dauert nur Augenblicke und lässt sich nicht abbrechen.
            ProgressView().controlSize(.small)
        } else if batch.isRunning {
            ProgressView(value: Double(batch.completedInRun), total: Double(max(1, batch.totalInRun))).frame(width: 140)
            Text(loc("\(batch.completedInRun) von \(batch.totalInRun)", "\(batch.completedInRun) of \(batch.totalInRun)"))
                .monospacedDigit()
            Button(loc("Abbrechen", "Cancel")) { batch.cancel() }
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)
        } else {
            // Ein zuvor geöffnetes Bild wartet im Hintergrund.
            if model.loaded != nil, batch.items.count != 1 {
                Button(loc("Zurück zum Bild", "Back to Image")) { model.closeBatch() }
                    .controlSize(.small)
                    .help(loc("Liste schließen und das vorher geöffnete Bild weiter bearbeiten",
                              "Close the list and continue with the image you opened before"))
            }
            Text(verbatim: imageCount(batch.items.count))
            if batch.skippedCount > 0 {
                Text(loc("\(batch.skippedCount) übersprungen", "\(batch.skippedCount) skipped"))
                    .help(loc("Kein unterstütztes Bild", "Not a supported image"))
            }
            if let plan { conflicts(plan) }
            if plan?.isExecutable != false { result(batch) }
        }
    }

    @ViewBuilder private func conflicts(_ plan: RenamePlan) -> some View {
        if plan.hasInvalidRegex {
            Text(loc("Ungültiger regulärer Ausdruck", "Invalid regular expression")).foregroundStyle(.red)
        } else if plan.issueCount > 0 {
            Text(plan.issueCount == 1 ? loc("1 Konflikt", "1 conflict")
                                      : loc("\(plan.issueCount) Konflikte", "\(plan.issueCount) conflicts"))
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder private func result(_ batch: BatchModel) -> some View {
        let saved = batch.savedURLs
        if let count = batch.renamedCount, batch.movesOriginals {
            DoneLabel(text: loc("\(count) umbenannt", "\(count) renamed"))
            Button(loc("Rückgängig", "Undo")) { Task { await batch.undoRename() } }
                .controlSize(.small)
                .help(loc("Alle alten Namen wiederherstellen (⌘Z)", "Restore all old names (⌘Z)"))
        }
        if batch.failedCount > 0 {
            Label(loc("\(batch.failedCount) fehlgeschlagen", "\(batch.failedCount) failed"),
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        if !saved.isEmpty {
            DoneLabel(text: loc("\(saved.count) gespeichert", "\(saved.count) saved"))
            Button(loc("Im Finder zeigen", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(saved) }
                .controlSize(.small)
        }
    }
}

private struct DoneLabel: View {
    let text: String

    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
    }
}

/// Meldung nach dem Speichern; verschwindet nach einigen Sekunden.
private struct SavedStatus: View {
    let file: SavedFile
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            DoneLabel(text: loc("Gespeichert: \(file.url.lastPathComponent)", "Saved: \(file.url.lastPathComponent)"))
                .truncationMode(.middle)
            Button(loc("Im Finder zeigen", "Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
                close()
            }
            .controlSize(.small)
            .fixedSize()
        }
        .task(id: file) {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { close() }
        }
    }
}
