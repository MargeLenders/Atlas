# Atlas

*Read this in [English](README.md).*

App nativa de macOS (Apple Silicon, cero dependencias externas) que vive en la barra de menús para crear **automatizaciones rápidas** a partir de **atajos de teclado**, **gestos multitouch del trackpad** y **esquinas físicas del trackpad**.

Todo sigue un único modelo unificado: **Disparador → App → Pasos encadenados**.

![Ventana principal de Atlas](docs/screenshots/main-window.png)

---

## Funcionalidades

- **Modelo unificado de automatizaciones:** cualquier disparador (**Teclado**, **Gesto** o **Esquina**) puede ejecutar uno o varios pasos encadenados sobre una app concreta o sobre **Todas las apps**.
- **Lectura de menús en vivo:** inspecciona los menús reales de la app abierta mediante Accesibilidad para elegir pasos sin escribir rutas a mano.
- **Reordenar pasos arrastrando y soltando:** arrastra las tarjetas de pasos directamente en el inspector para cambiar el orden de ejecución.
- **Gestos multitouch + modificadores:** soporta *Swipe* (3, 4 y 5 dedos), *Tap* (3, 4 y 5), *Doble Tap* (2, 3, 4 y 5), *TipTap* (1 y 2), *Pinch* (5 dedos) y 4 *Esquinas* (*Tap* o *Click físico*), con modificadores opcionales (`⌃ ⌥ ⇧ ⌘`), detector en vivo y aviso de choques con macOS.
- **Apps excluidas en reglas globales:** permite activar una regla en **Todas las apps** excepto en las apps concretas que excluyas.
- **Feedback háptico en el trackpad:** respuesta táctil configurable del Taptic Engine (*Desactivada*, *Sutil* o *Firme*) al disparar gestos o esquinas.
- **Plantillas base y duplicado rápido:** 13 plantillas listas para usar, duplicado con `⌘D` y duplicado directo hacia otra app.
- **Bilingüe (Inglés y Español):** catálogo nativo `Localizable.xcstrings` que se adapta automáticamente al idioma de macOS.
- **Ajustes y copias de seguridad:** arranque al iniciar sesión (`SMAppService`), tiempos de ejecución configurables y exportación/importación JSON con respaldo automático previo.

---

## Capturas

![Gestos con modificador y apps excluidas](docs/screenshots/gestures-modifiers.png)
![Plantillas base](docs/screenshots/templates.png)
![Ajustes de Atlas](docs/screenshots/settings.png)

---

## Requisitos

- **macOS 27** (Apple Silicon)
- **Xcode 27**
- Cero dependencias externas (solo frameworks nativos de Apple: `SwiftUI`, `AppKit`, `Carbon`, `CoreGraphics`, `ApplicationServices`, `ServiceManagement`)
- **App Sandbox desactivado** (necesario para leer menús de otras apps, escuchar atajos globales y detectar gestos multitouch)
- Permiso de **Accesibilidad** en *Configuración del Sistema → Privacidad y seguridad → Accesibilidad*

---

## Compilar y probar desde terminal

```bash
# Compilar Debug
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Debug build

# Compilar Release (para /Applications)
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Release build

# Ejecutar tests unitarios
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Debug ENABLE_DEBUG_DYLIB=NO build
xcodebuild -project Atlas.xcodeproj -scheme AtlasTests -configuration Debug ENABLE_DEBUG_DYLIB=NO test
```

---

## Respaldos locales

Atlas guarda sus automatizaciones en:

```text
~/Library/Application Support/Atlas/automations.json
```

Antes de restaurar un archivo JSON externo, guarda automáticamente una copia de seguridad previa en:

```text
~/Library/Application Support/Atlas/Backups/
```
