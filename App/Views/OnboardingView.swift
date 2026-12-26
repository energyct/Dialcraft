import SwiftUI

struct OnboardingView: View {
    let onConfigureKey: () -> Void
    let onStartCreating: () -> Void
    @State private var page = 0
    @State private var showAuthKeyGuide = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                onboardingPage(
                    icon: "paintbrush.pointed.fill",
                    iconColor: .cyan,
                    title: "Design your watchfaces",
                    subtitle: "Create custom faces at the exact 212×520 resolution of Xiaomi Smart Band 11: digital, analog, health rings, weather, and Always-On Display.",
                    tag: 0
                )
                onboardingPage(
                    icon: "lock.shield.fill",
                    iconColor: .green,
                    title: "100% private and offline",
                    subtitle: "No external servers, no ads, and zero data collection. Your Auth Key stays strictly inside your iPhone's encrypted Keychain.",
                    tag: 1
                )
                onboardingPage(
                    icon: "wave.3.right.circle.fill",
                    iconColor: .blue,
                    title: "Direct BLE connection",
                    subtitle: "Force-close Mi Fitness before connecting to your band: iOS does not allow two apps to share the same Bluetooth session.",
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
                        Text("Continue")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Skip") {
                        onStartCreating()
                    }
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                } else {
                    Button {
                        onConfigureKey()
                    } label: {
                        Text("Configure Auth Key")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("How to get your Auth Key") {
                        showAuthKeyGuide = true
                    }
                    .font(.subheadline.weight(.medium))

                    Button("Start from Home") {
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
        .sheet(isPresented: $showAuthKeyGuide) {
            AuthKeyGuideSheet()
        }
    }

    private func onboardingPage(
        icon: String,
        iconColor: Color,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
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
