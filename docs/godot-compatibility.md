# Kompatibilität mit Godot 4.6.3 Mobile

Die Versionen sind Prüfstände, keine zusätzlich installierten Pakete. Für keine der optionalen Erweiterungen liegen gemessene iPhone-Speicherwerte vor. Die Spalte RAM nennt die relevanten Kostentreiber.

| Komponente und Lizenz | iOS und native Abhängigkeiten | RAM und Risiko | Empfehlung und Alternative |
|---|---|---|---|
| [Terrain3D 1.1.0](https://github.com/TokisanGames/Terrain3D/releases/tag/v1.1.0-stable), MIT | C++ GDExtension mit Shadern. Release für neuere Godot-Versionen, iOS-ARM64-Binary für den Pin nicht bestätigt | Höhenkarten, Splatmaps, hoch | Vor Integration separater Metal-Test. Derzeit begrenzte Mesh-Kacheln |
| [Voxel Tools 1.7](https://github.com/Zylann/godot_voxel/releases/tag/v1.7), MIT | veröffentlichter Modulbuild auf 4.7, eigene iOS-Templates oder passende GDExtension erforderlich | Voxelblöcke, Mesh-Jobs, hoch | Kein Einsatz für flache Wohnungsgrundrisse. Stattdessen 2,5D-Daten |
| [Material Maker 1.8](https://github.com/RodZill4/material-maker/releases/tag/1.8), MIT | Desktop-Werkzeug, keine iOS-Bibliothek beim Offline-Export | Texturauflösung und Mips, niedrig | Normalen und ORM offline backen, ASTC testen. Alternativ StandardMaterial3D |
| [NavigationMesh 4.6](https://docs.godotengine.org/en/4.6/tutorials/navigation/navigation_using_navigationmeshes.html), Godot MIT, [Recast](https://github.com/recastnavigation/recastnavigation) zlib | eingebaute Navigation im Standardtemplate, kein weiterer Linkschritt | Bake-Geometrie und Polygone, mittel | In Phase 3 offline je Kachel backen. Kein Laufzeit-Bake pro Frame. Alternativ Fahrspurgraph |
| [Wicked Engine 0.72.156](https://github.com/turanszkij/WickedEngine/releases/tag/v0.72.156), MIT | eigenständige C++ Engine, kein verifizierter iOS-Godot-Backendpfad | doppelte GPU-Ressourcen, sehr hoch | Nicht integrieren. Mobile-Licht, Materialemission und gebackene Beleuchtung |

[Godot-Systemanforderungen](https://docs.godotengine.org/en/4.6/about/system_requirements.html) und [iOS-Compilerpfad](https://docs.godotengine.org/en/4.6/engine_details/development/compiling/compiling_for_ios.html) vor einem Versionswechsel erneut prüfen. Das Template bestimmt die native ABI. Eine Desktop-Erweiterung ist kein iOS-Funktionsnachweis. Vor Distribution Godot- und Drittanbieterhinweise gemäß [Lizenzleitfaden](https://docs.godotengine.org/en/4.6/about/complying_with_licenses.html) mitliefern.
