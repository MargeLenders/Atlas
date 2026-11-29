# Atlas — Progreso v1

Registro de avance paso a paso de Atlas (macOS 27.2, SwiftUI + AppKit, sin Sandbox).

## Pasos de la v1
- [x] **Paso 1:** Ventana base a pantalla completa sin bordes con `Esc` para cerrar
- [x] **Paso 2:** Manejo del permiso de Grabación de pantalla (`CGPreflightScreenCaptureAccess` / `CGRequestScreenCaptureAccess`)
- [x] **Paso 3:** Listar todas las ventanas de todos los Spaces con ScreenCaptureKit (`SCShareableContent`) + filtro limpio
- [x] **Paso 4:** Cuadrícula con ícono y título
- [x] **Paso 5:** Miniaturas reales en paralelo (`SCScreenshotManager.captureScreenshot`)
- [x] **Paso 6:** Orden alfabético por nombre de app + estilo flotante Exposé base
- [x] **Paso 7:** Indicador de Space por ventana (módulo `PrivateAPI/` detrás de `SpacesProviding`)
- [x] **Paso 8:** Tira de Spaces siempre visible (`SpacesStripView`) con conteo y filtro opcional
- [x] **Paso 9:** Clic en una miniatura para saltar a esa ventana (cambiar de Space, desminimizar y enfocar)

## Mejoras aplicadas
- [x] Layout dinámico a pantalla completa estilo Exposé (auto-escala filas, columnas y miniaturas para llenar todo el monitor con filas centradas)
- [x] Filtrado de ventanas fantasma sin Space asignado (cuando SkyLight devuelve Spaces) y firma estable `Apple Development`
- [x] Miniaturas visuales `16:10` de cada Space en la tira superior (estilo Mission Control, grandes `188×116 px`, centradas horizontalmente y sin encabezado de texto)
- [x] Clic en el fondo vacío cierra Atlas (como Mission Control)

## Avance v2
- [x] Arrastrar una miniatura sobre un Space de la tira superior para moverla a ese Space (`DragGesture` + `WindowSpaceMoverService` compatible con SIP, con salto directo `Control + 1..9` y respaldo ágil `Control + ←/→`)
