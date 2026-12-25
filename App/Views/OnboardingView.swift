import SwiftUI

struct OnboardingView: View {
    let onConfigureKey: () -> Void
    let onStartCreating: () -> Void
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                onboardingPage(
                    icon: "paintbrush.pointed.fill",
                    iconColor: .cyan,
                    title: "Crea i tuoi quadranti",
                    subtitle: "Progetta watchface su misura alla risoluzione esatta 212×520 dello Xiaomi Smart Band 11: digitale, analogico, salute, meteo e Always-On Display.",
                    tag: 0
                )
                onboardingPage(
                    icon: "lock.shield.fill",
                    iconColor: .green,
                    title: "100% privata e offline",
                    subtitle: "Nessun server esterno, nessuna pubblicità e nessun dato raccolto. La tua Auth Key resta esclusivamente nel Keychain cifrato di iOS.",
                    tag: 1
                )
                onboardingPage(
                    icon: "wave.3.right.circle.fill",
                    iconColor: .blue,
                    title: "Connessione diretta BLE",
                    subtitle: "Chiudi forzatamente Mi Fitness prima di connetterti al Band: su iOS due app non possono condividere la stessa sessione Bluetooth.",
                    tag: 2
                )
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            VStack(spacing: 12) {
                if page < 2 {
                    Button {
                        withAnimation { page += 1 }
                    } label: {
                        Text("Continua")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Salta") {
                        onStartCreating()
                    }
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                } else {
                    Button {
                        onConfigureKey()
                    } label: {
                        Text("Configura Auth Key")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Esplora subito l'Editor") {
                        onStartCreating()
                    }
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
            .padding(.top, 12)
        }
    }

    private func onboardingPage(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        tag: Int
    ) -> some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle()
                    .fill(iconColor.opacity(0.14))
                    .frame(width: 112, height: 112)
                Image(systemName: icon)
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundColor(iconColor)
            }
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Text(subtitle)
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            Spacer()
        }
        .tag(tag)
    }
}
