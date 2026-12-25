# Atlas — Progreso

Registro de avance de Atlas (macOS 27, SwiftUI + AppKit, Apple Silicon, sin Sandbox).

## v1 (Completada)
- [x] App nativa en barra de menús (`MenuBarExtra`) sin ícono en el Dock
- [x] Modelo unificado `AtlasAutomation` (Teclado, Gesto multitouch y Esquina → App → Pasos)
- [x] Lectura de menús en vivo vía Accesibilidad (`LiveMenuPickerSheet` + `AppMenuInspectorService`)
- [x] Monitor global de atajos (`CGEventTap`) y detector multitouch (`MultitouchSupport.framework` aislado en `PrivateAPI/`)
- [x] 18 acciones del sistema integradas + abrir/alternar apps + pausas manuales
- [x] Ventana principal de 3 columnas con buscador, inspector derecho y detector en vivo
- [x] Ajustes generales, arranque al iniciar sesión (`SMAppService`) y respaldos JSON con copia de seguridad automática previa

## V2 (Completada)
- [x] **Fase 1 (4.2):** Limpieza de 16 archivos heredados sin uso + actualización de `GEMINI.md` y `PROGRESS.md`
- [x] **Fase 2 (Nuevo):** Reordenar pasos arrastrando y soltando en el inspector
- [x] **Fase 3 (3.2):** Duplicado mejorado (`⌘D`, duplicar en otra app) y galería de plantillas base
- [x] **Fase 4 (2.1):** Modificador + Gesto / Esquina (`⌃ ⌥ ⇧ ⌘`)
- [ ] **Fase 5 (2.2):** Feedback háptico en el trackpad (en pausa temporal hasta revisar integración con Force Touch)
- [x] **Fase 6 (2.3):** Apps excluidas en reglas globales (`Todas las apps` excepto X)
