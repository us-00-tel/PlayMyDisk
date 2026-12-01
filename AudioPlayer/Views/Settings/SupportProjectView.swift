import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Кошелёк для пожертвований: что можно отправить, в какой сети и на какой адрес.
struct DonationWallet: Identifiable, Hashable {
    let id: String
    /// Что показываем в списке: «USDT · TRON (TRC-20)».
    let title: String
    /// Что ещё можно отправить на этот адрес.
    let accepts: String
    let address: String
    /// Предупреждение под QR-кодом.
    let warning: String
}

enum DonationWallets {
    /// Адреса проверены по контрольным суммам (BTC bech32, TRON base58check, EIP-55, TON crc16).
    static var all: [DonationWallet] {
        [
            DonationWallet(
                id: "usdt-tron",
                title: "USDT · TRON (TRC-20)",
                accepts: tr("Также принимается TRX."),
                address: "TVnnSLKPNSxsFmmrUNswvKDzxePGELT1kV",
                warning: tr("Отправляйте только в сети TRON (TRC-20). Перевод из другой сети будет потерян.")
            ),
            DonationWallet(
                id: "usdt-ton",
                title: "USDT · TON",
                accepts: tr("Также принимается Toncoin (TON)."),
                address: "UQCtFKdPOXz54x3pZWuCcT_F5ZKEx2bqCVxwaAdanJF0HgN7",
                warning: tr("Отправляйте только в сети TON. Перевод из другой сети будет потерян.")
            ),
            DonationWallet(
                id: "btc",
                title: "Bitcoin (BTC)",
                accepts: "",
                address: "bc1qljsq7c943skpkk0kmwjz9cyukgf9vckkpxz360",
                warning: tr("Отправляйте только биткоин в сети Bitcoin.")
            ),
            DonationWallet(
                id: "eth",
                title: "Ethereum (ETH, USDT ERC-20)",
                accepts: tr("Комиссия сети Ethereum высокая — для небольших сумм удобнее TRON или TON."),
                address: "0x642dA45f8709cBA3B3c9707533eFceBdF095d943",
                warning: tr("Отправляйте только в сети Ethereum (ERC-20).")
            ),
            DonationWallet(
                id: "sol",
                title: "Solana (SOL, USDT)",
                accepts: "",
                address: "GAWnK5FMJdyAN2r8uJc86YuHKYQEXaNDNoASy1moUuFZ",
                warning: tr("Отправляйте только в сети Solana.")
            ),
        ]
    }
}

/// «О приложении → Поддержать проект»: выбор валюты, QR-код, адрес, копирование.
struct SupportProjectView: View {
    @State private var selectedID = "usdt-tron"
    @State private var copied = false

    private var wallets: [DonationWallet] { DonationWallets.all }
    private var wallet: DonationWallet { wallets.first { $0.id == selectedID } ?? wallets[0] }

    var body: some View {
        List {
            Section {
                Text(tr("Плеер бесплатный! Благодарим за использование! Если есть желание поддержать проект и разработчиков, будем рады любой сумме. Спасибо!"))
                    .font(.subheadline)
            }

            Section(tr("Валюта и сеть")) {
                Picker(tr("Валюта и сеть"), selection: $selectedID.withHaptic()) {
                    ForEach(wallets) { item in
                        Text(item.title).tag(item.id)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Section {
                VStack(spacing: 14) {
                    if let image = QRCode.image(for: wallet.address) {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 220, height: 220)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(tr("QR-код адреса"))
                    }
                    Text(wallet.address)
                        .font(.system(.footnote, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                    Text(wallet.warning)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                    if !wallet.accepts.isEmpty {
                        Text(wallet.accepts)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)

                Button {
                    UIPasteboard.general.string = wallet.address
                    Haptics.select()
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Label(copied ? tr("Скопировано") : tr("Скопировать адрес"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                ShareLink(item: wallet.address) {
                    Label(tr("Поделиться адресом"), systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text(tr("Перед отправкой проверьте первые и последние символы адреса. Переводы в криптовалюте нельзя отменить."))
            }
        }
        .navigationTitle(tr("Поддержать проект"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: selectedID) { _, _ in copied = false }
    }
}

/// QR-код из текста средствами iOS (Core Image).
enum QRCode {
    static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
