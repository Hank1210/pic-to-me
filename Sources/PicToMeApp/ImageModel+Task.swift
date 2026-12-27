import Foundation

extension ImageModel {
    /// Die Aufgabe, die das Fenster gerade zeigt. Ohne Bild gilt die Wahl für das nächste, das geöffnet wird.
    var task: ImageTask {
        if let batch { return ImageTask(batch.mode) }
        if loaded == nil { return chosenTask }
        return isResizingOnly ? .resize : .crop
    }

    func canUse(_ task: ImageTask) -> Bool {
        !isBusy && (task == self.task || reasonAgainst(task) == nil)
    }

    /// Warum eine Aufgabe gerade nicht geht; `nil`, wenn nichts dagegen spricht.
    func reasonAgainst(_ task: ImageTask) -> String? {
        if let batch {
            return task == .crop && batch.items.count > 1
                ? loc("Zuschneiden geht nur mit einem einzelnen Bild", "Only a single image can be cropped") : nil
        }
        // Skalieren geht auch ohne Datei, Umbenennen braucht eine.
        return (task == .rename || task == .both) && loaded != nil && fileURL == nil
            ? loc("Ein eingefügtes Bild hat noch keine Datei. Speichere es zuerst.",
                  "A pasted image has no file yet. Save it first.") : nil
    }

    /// Wechselt die Aufgabe und nimmt das geöffnete Bild oder die Liste mit.
    func use(_ task: ImageTask) async {
        guard canUse(task), task != self.task else { return }
        chosenTask = task
        if let batch {
            if let mode = task.batchMode { return batch.use(mode) }
            await cropOnlyItem(of: batch)
        } else if loaded != nil, sourceURL == nil, task == .crop || task == .resize {
            setResizingOnly(task == .resize)
        } else if let mode = task.batchMode, let fileURL {
            await openBatch([fileURL], mode: mode)
        }
    }

    var canStartOver: Bool { (loaded != nil || batch != nil) && !isBusy }

    var isBusy: Bool { isLoading || isSaving || batch?.isRunning == true }
}
