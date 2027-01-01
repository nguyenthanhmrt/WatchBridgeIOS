import SwiftUI

struct WatchSettingsScreen: View {
    @EnvironmentObject var client: WatchClientManager
    @State private var pinInput: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(client.transportMode.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundColor(client.transportMode == .disconnected ? .orange : .green)
                    Text(client.connectedPhoneName)
                        .font(.caption2)
                        .foregroundColor(.gray)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .watchGlassCard()

                Toggle("Không làm phiền", isOn: $client.quickToggles.doNotDisturb)
                    .onChange(of: client.quickToggles.doNotDisturb) { _ in client.pushQuickToggles() }
                    .font(.caption2)

                Toggle("Chế độ rạp hát", isOn: $client.quickToggles.theaterMode)
                    .onChange(of: client.quickToggles.theaterMode) { _ in client.pushQuickToggles() }
                    .font(.caption2)

                Toggle("Đèn pin sáng", isOn: $client.quickToggles.flashlightOn)
                    .onChange(of: client.quickToggles.flashlightOn) { _ in client.pushQuickToggles() }
                    .font(.caption2)

                Toggle("Khóa nước", isOn: $client.quickToggles.waterLock)
                    .onChange(of: client.quickToggles.waterLock) { _ in client.pushQuickToggles() }
                    .font(.caption2)

                VStack(alignment: .leading, spacing: 4) {
                    Text("PIN ghép đôi iPhone")
                        .font(.caption2)
                        .foregroundColor(.gray)
                    TextField("6 chữ số", text: $pinInput)
                        .onAppear { pinInput = client.pairingPin }
                    Button("Kết nối lại với PIN") {
                        client.reconnectWithPin(pinInput.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .font(.caption2.weight(.bold))
                    .tint(.orange)
                }
                .watchGlassCard()
            }
            .padding(.horizontal, 4)
        }
    }
}
