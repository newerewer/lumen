import SwiftUI

// MARK: - Настройки: только общее про приложение. Всё применяется сразу.

struct SettingsPage: View {
    @Environment(Store.self) private var store
    @State private var confirmUninstall = false
    @AppStorage("theme") private var theme: ThemeChoice = .system

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(title: "Настройки", subtitle: "Применяются сразу")

            AboutCard()

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Общие").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Toggle(isOn: Binding(get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) })) {
                        toggleLabel("Запускать Lumen при входе в систему",
                                    "Lumen будет в строке меню сразу после включения Mac")
                    }
                    .toggleStyle(BrandToggleStyle())
                    CardDivider()
                    Toggle(isOn: Binding(get: { store.autoConnect }, set: { store.setAutoConnect($0) })) {
                        toggleLabel("Включать туннель при запуске Lumen",
                                    "Без пароля. Если включён другой VPN — подождёт, пока его выключат. Выключили туннель кнопкой — до следующего запуска Lumen он сам не включится")
                    }
                    .toggleStyle(BrandToggleStyle())
                    CardDivider()
                    HStack {
                        Text("Тема").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                        Spacer()
                        ThemePicker(selection: $theme)
                    }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Обслуживание").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                            Text(store.coreInstalled ? "Ядро установлено: sing-box и kill switch" : "Ядро установится при первом подключении")
                                .font(.system(size: 12.5))
                                .foregroundStyle(store.coreInstalled ? Palette.ok : Palette.silverDim)
                        }
                        Spacer()
                        if store.coreInstalled {
                            Button(store.busy == "install" ? "Устанавливаю…" : "Переустановить") { store.reinstallCore() }
                                .buttonStyle(SecondaryButtonStyle())
                                .disabled(store.busy != nil)
                            Button("Удалить ядро") { confirmUninstall = true }
                                .buttonStyle(SecondaryButtonStyle(tint: Palette.loss))
                                .disabled(store.busy != nil)
                        }
                    }
                    Text("Ядро — служба kill switch, правило sudo только для команды управления ядром и копия sing-box из приложения. Ставится при первом «Подключить» (один раз нужен пароль администратора). Happ не трогается. Удаление снимает и kill switch.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .confirmationDialog("Удалить ядро и выключить kill switch?", isPresented: $confirmUninstall) {
            Button("Удалить", role: .destructive) { store.uninstallCore() }
        } message: {
            Text("После этого запросы к Anthropic смогут уходить напрямую с вашего IP.")
        }
    }

    private func toggleLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
            Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
