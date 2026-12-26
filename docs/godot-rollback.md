# Rückfall und Entfernung

Die normale AR-App hat keine Godot-Laufzeit. Für den Rückfall den Standard-Runner ohne Swift-Bedingung ENABLE_GODOT und ohne Dart-Define installieren. Die digitale Test-App kann unabhängig entfernt werden. Dabei gehen nur ihre lokalen Prototypdaten verloren. Keine produktiven Speicherdateien löschen. Ein ausstehender Startmarker führt nie zu einem automatischen Neustart der digitalen App.

Für die vollständige Rücknahme den Draft ohne Merge schließen und main verwenden. Nach einer späteren Integration die Feature-Commits in umgekehrter Reihenfolge auf einem Rücknahmebranch revertieren. Insbesondere das zusätzliche Xcode-Quellfile samt Referenz, AppDelegate-Hook, Garage, Spielweltmodul, Datenkopien, Tests, Generator und nur die beiden experimentellen Workflows zurücknehmen. art_pipeline, bestehende USDZs, Jolt und das getrennte AR-Godot-Experiment erhalten. Dann Flutter-Tests und den Standardbuild ohne Defines prüfen.
