import SwiftUI

struct OverlayView: View {
    let showsContent: Bool
    let permissionService: ScreenCapturePermissionService
    let windowDiscoveryService: WindowDiscoveryService
    let onSelectWindow: (WindowItem) -> Void
    let onMoveWindow: (WindowItem, SpaceInfo) -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.78)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if permissionService.hasPermission {
                        onDismiss()
                    }
                }

            if showsContent {
                if permissionService.hasPermission {
                    WindowGridView(
                        windowDiscoveryService: windowDiscoveryService,
                        onSelectWindow: onSelectWindow,
                        onMoveWindow: onMoveWindow
                    )
                } else {
                    permissionPromptView
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var permissionPromptView: some View {
        VStack(spacing: 20) {
            Image(systemName: "rectangle.on.rectangle.angled")
                .font(.system(size: 42))
                .foregroundStyle(.white.opacity(0.9))

            Text("Atlas necesita permiso de Grabación de pantalla")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text("macOS requiere este permiso para ver y mostrar las ventanas abiertas de tus otras apps. Atlas no graba ni guarda nada.")
                .font(.body)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            HStack(spacing: 12) {
                Button("Solicitar permiso") {
                    permissionService.requestPermission()
                }
                .buttonStyle(.borderedProminent)

                Button("Abrir Ajustes del Sistema") {
                    permissionService.openSystemSettings()
                }
                .buttonStyle(.bordered)

                Button("Volver a comprobar") {
                    permissionService.refreshPermissionStatus()
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)

            Text("Si acabas de activar el permiso en Ajustes, macOS puede pedirte reiniciar Atlas. Pulsa Esc para cerrar.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
        }
        .padding(32)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

#Preview {
    OverlayView(
        showsContent: true,
        permissionService: ScreenCapturePermissionService(),
        windowDiscoveryService: WindowDiscoveryService(),
        onSelectWindow: { _ in },
        onMoveWindow: { _, _ in },
        onDismiss: {}
    )
}
