# Atlas

App nativa de macOS (Apple Silicon) que vive en la barra de menús para crear **automatizaciones rápidas** a partir de atajos de teclado, gestos multitouch del trackpad y esquinas físicas del trackpad.

## Funcionalidades (v1)

- **Modelo unificado de automatizaciones:** cualquier disparador (**Teclado**, **Gesto** o **Esquina**) puede ejecutar uno o varios pasos encadenados sobre una app concreta o sobre todas las apps.
- **Atajos de teclado globales:** intercepta combinaciones personalizadas y ejecuta secuencias de menús de la app, pulsaciones de teclado, acciones del sistema, pausas o abrir/alternar apps.
- **Lectura de menús en vivo:** inspecciona los menús reales de la app abierta mediante Accesibilidad para elegir pasos sin escribir rutas a mano.
- **Gestos multitouch del trackpad:** soporta *Swipe* (3, 4 y 5 dedos), *Tap* (3, 4 y 5 dedos), *Doble Tap* (2, 3, 4 y 5 dedos), *TipTap* (1 y 2 dedos) y *Pinch* (5 dedos), con detector en vivo y aviso de choques con gestos nativos de macOS.
- **Esquinas del trackpad:** dispara automatizaciones con *Tap* o *Click físico* en cualquiera de las 4 esquinas físicas del trackpad.
- **Acciones del sistema integradas:** Mission Control + mostrar Spaces, Exposé de la app actual, mostrar escritorio, cambiar de Space, app anterior, volumen, brillo, multimedia, bloqueo de pantalla y modo oscuro.
- **Ajustes y copias de seguridad:** arranque al iniciar sesión, tiempos configurables de ejecución (pausa entre pasos, espera máxima por un menú, detener al primer fallo), exportación e importación JSON con respaldo automático previo.

## Requisitos

- macOS 27 (Apple Silicon)
- Xcode 27
- Cero dependencias externas (solo frameworks nativos de Apple: SwiftUI, AppKit, Carbon, CoreGraphics, ApplicationServices, ServiceManagement)
- **App Sandbox desactivado** (necesario para leer menús de otras apps, escuchar atajos globales y detectar gestos multitouch)
- Permiso de **Accesibilidad** en Configuración del Sistema → Privacidad y seguridad → Accesibilidad

## Arquitectura

```text
Atlas/
├── App/          # Entrada SwiftUI (MenuBarExtra), controlador principal y ventana de configuración
├── Models/       # Modelo unificado AtlasAutomation, disparadores, pasos y acciones del sistema
├── Services/     # Persistencia/migración JSON, monitor global de atajos, ejecutor de secuencias e inspector de menús
├── Views/        # Ventana de 3 columnas, inspector, selector visual de gestos/esquinas y modal Añadir app
└── PrivateAPI/   # Detección multitouch y utilidades privadas aisladas detrás de protocolos
```

## Compilar desde terminal

```bash
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Debug build
```

## Respaldos locales

Atlas guarda sus automatizaciones en:

```text
~/Library/Application Support/Atlas/automations.json
```

Antes de restaurar un archivo JSON externo, guarda automáticamente una copia de seguridad previa en:

```text
~/Library/Application Support/Atlas/Backups/
```
