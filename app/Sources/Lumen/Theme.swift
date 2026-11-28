import AppKit
import SwiftUI

// Палитра Lumen: холодные нейтрали с оттенком ириса (hue 280), фирменный акцент — фиолетовый
// «ирис» с переходом индиго → ирис → бирюза. Зелёный (ok) — только смысловой «всё хорошо».
// Каждый цвет — пара «светлая / тёмная»: macOS сама выбирает по оформлению окна.
enum Palette {
    static let bg = Color.adaptive(light: 0xF3F3F8, dark: 0x090A10)
    static let surface = Color.adaptive(light: 0xFFFFFF, dark: 0x11121A)
    static let surface2 = Color.adaptive(light: 0xEDEDF4, dark: 0x1A1B24)
    static let border = Color.adaptive(light: 0xE2E2EB, dark: 0x24262F)
    static let borderStrong = Color.adaptive(light: 0xCDCDD9, dark: 0x363742)
    static let fg = Color.adaptive(light: 0x15161D, dark: 0xF4F5F8)
    static let silver = Color.adaptive(light: 0x343541, dark: 0xCCCDD6)
    static let silverDim = Color.adaptive(light: 0x5B5C69, dark: 0x9697A2)
    static let silverFaint = Color.adaptive(light: 0x7B7C89, dark: 0x7E7F8A)
    static let accent = Color.adaptive(light: 0x6E57E0, dark: 0x907BF8)
    static let accentBright = Color.adaptive(light: 0x5B45CF, dark: 0xB19FFF)
    static let accentDim = Color.adaptive(light: 0xA597F0, dark: 0x6754BE)
    static let indigo = Color.adaptive(light: 0x3F5FD9, dark: 0x4364DF)
    static let cyan = Color.adaptive(light: 0x1FA6C6, dark: 0x4CD1EE)
    static let ok = Color.adaptive(light: 0x0F9E74, dark: 0x40D4A6)
    static let loss = Color.adaptive(light: 0xDC3F46, dark: 0xF75C61)
    static let warn = Color.adaptive(light: 0xC27E0C, dark: 0xEFA831)
    static let info = Color.adaptive(light: 0x2A8BC6, dark: 0x4CB0E5)

    /// Фон и рамка поля ввода: заметно отличаются от карточки, на которой лежат.
    static let field = Color.adaptive(light: 0xF4F4F9, dark: 0x23242F)
    static let fieldBorder = Color.adaptive(light: 0xCBCBD8, dark: 0x3A3B48)
    /// Поле, лежащее прямо на фоне окна (не на карточке).
    static let fieldOnBg = Color.adaptive(light: 0xFFFFFF, dark: 0x1C1D28)
    /// Тонкая рамка карточек и групп.
    static let hairline = Color.adaptive(light: 0x000000, lightAlpha: 0.08, dark: 0xFFFFFF, darkAlpha: 0.07)
    /// Верх градиента карточки.
    static let cardTop = Color.adaptive(light: 0xFFFFFF, dark: 0x1A1B24)

    /// Фирменный градиент: индиго → ирис.
    static var brandGradient: LinearGradient {
        LinearGradient(colors: [indigo, accent], startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// Цвет, который сам переключается между светлой и тёмной темой.
    static func adaptive(light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: dark, alpha: darkAlpha)
                : NSColor(hex: light, alpha: lightAlpha)
        })
    }
}

/// Выбор темы в «Настройках»: системная, светлая или тёмная.
enum ThemeChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Системная"
        case .light: "Светлая"
        case .dark: "Тёмная"
        }
    }
    /// Оформление всего приложения: окно, меню в строке меню и цвета палитры.
    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum Radius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 10
    static let card: CGFloat = 16
}

// MARK: - Фон окна: холодный тёмный, мягкое свечение ириса из правого нижнего угла и бирюзы слева сверху

struct AppBackground: View {
    var body: some View {
        ZStack {
            Palette.bg
            RadialGradient(colors: [Palette.accent.opacity(0.10), .clear],
                           center: UnitPoint(x: 1.05, y: 1.1), startRadius: 0, endRadius: 700)
            RadialGradient(colors: [Palette.cyan.opacity(0.035), .clear],
                           center: UnitPoint(x: 0.1, y: -0.1), startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Карточка: без жёсткой рамки, с бликом по верхней кромке

struct Card<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.cardTop, Palette.surface],
                                         startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Palette.hairline, Palette.hairline.opacity(0.35)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

struct CardDivider: View {
    var body: some View { Rectangle().fill(Palette.border).frame(height: 1) }
}

// MARK: - Кнопки

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(Palette.brandGradient)
                    .brightness(configuration.isPressed ? -0.08 : 0)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: Palette.accent.opacity(enabled ? 0.35 : 0), radius: 10, y: 3)
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Palette.fg
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(configuration.isPressed ? Palette.borderStrong.opacity(0.6) : Palette.surface2,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Palette.hairline))
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(configuration.isPressed ? Palette.fg : Palette.silverDim)
            .frame(width: 34, height: 34)
            .background(configuration.isPressed ? Palette.surface2 : .clear,
                        in: RoundedRectangle(cornerRadius: Radius.md))
            .contentShape(Rectangle())
    }
}

// MARK: - Тумблер

struct BrandToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? AnyShapeStyle(Palette.brandGradient) : AnyShapeStyle(Palette.borderStrong))
                        .frame(width: 38, height: 22)
                    Circle().fill(configuration.isOn ? Color.white : Palette.silverDim)
                        .frame(width: 16, height: 16)
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                        .padding(3)
                }
                .animation(.easeOut(duration: 0.16), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Индикатор статуса (точка с мягким свечением)

enum Tone {
    case ok, warn, bad, idle
    var color: Color {
        switch self {
        case .ok: Palette.ok
        case .warn: Palette.warn
        case .bad: Palette.loss
        case .idle: Palette.silverFaint
        }
    }
}

/// Индикатор статуса: плитка со значком тоннеля (арка и точка), подсвеченная цветом состояния.
/// Когда всё хорошо, точка в тоннеле мягко «дышит».
struct StatusOrb: View {
    var tone: Tone
    var size: CGFloat = 46
    @State private var pulse = false

    var body: some View {
        let c = tone.color
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(LinearGradient(colors: [c.opacity(0.22), c.opacity(0.06)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .strokeBorder(c.opacity(0.35), lineWidth: 1)
            Arch()
                .stroke(c, style: StrokeStyle(lineWidth: max(1.6, size * 0.075), lineCap: .round))
                .frame(width: size * 0.42, height: size * 0.46)
                .offset(y: size * 0.04)
            Circle().fill(c)
                .frame(width: size * 0.14, height: size * 0.14)
                .offset(y: size * 0.12)
                .shadow(color: c.opacity(tone == .idle ? 0 : 0.9), radius: pulse && tone == .ok ? 6 : 3)
        }
        .frame(width: size, height: size)
        .shadow(color: c.opacity(tone == .idle ? 0 : 0.25), radius: 10)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

struct Dot: View {
    var tone: Tone
    var body: some View { Circle().fill(tone.color).frame(width: 8, height: 8) }
}

// MARK: - Строка проверки (галочка / крестик + текст + подпись)

struct CheckRow: View {
    var tone: Tone
    var title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(tone.color)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var icon: String {
        switch tone {
        case .ok: "checkmark.circle"
        case .warn: "exclamationmark.circle"
        case .bad: "xmark.circle"
        case .idle: "circle.dashed"
        }
    }
}

// MARK: - Поле ввода

/// Текстовое поле с бледной подсказкой (системная подсказка на macOS красится цветом текста).
struct InputField: View {
    var placeholder: String
    @Binding var text: String

    init(_ placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        self._text = text
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder).foregroundStyle(Palette.silverFaint)
                    .lineLimit(1)
                    .allowsHitTesting(false)
            }
            TextField("", text: $text)
        }
    }
}

struct FieldStyle: ViewModifier {
    var mono = false
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(mono ? .system(size: 13, design: .monospaced) : .system(size: 13))
            .foregroundStyle(Palette.fg)
            .focused($focused)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Palette.field, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(focused ? Palette.accent : Palette.fieldBorder, lineWidth: focused ? 1.5 : 1))
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

extension View {
    func field(mono: Bool = false) -> some View { modifier(FieldStyle(mono: mono)) }
}

struct FieldLabel: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.silverDim)
    }
}

// MARK: - Заголовок страницы

struct PageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 26, weight: .bold)).foregroundStyle(Palette.fg)
                if let subtitle {
                    Text(subtitle).font(.system(size: 14)).foregroundStyle(Palette.silverDim)
                }
            }
            Spacer()
            trailing
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct Banner: View {
    var tone: Tone
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: tone == .bad ? "xmark.octagon" : "exclamationmark.triangle")
                .foregroundStyle(tone.color)
            Text(text).font(.system(size: 13)).foregroundStyle(Palette.silver)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(tone.color.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(tone.color.opacity(0.35)))
    }
}

// MARK: - Большая кнопка питания (как в VPN-клиентах)

struct PowerButton: View {
    var state: Store.TunnelState
    var action: () -> Void
    @State private var hover = false

    private var isOn: Bool { state == .on }
    private var tint: Color {
        switch state {
        case .on, .starting: Palette.accent
        case .broken: Palette.loss
        case .blockedByVPN: Palette.warn
        default: Palette.borderStrong
        }
    }

    var body: some View {
        Button(action: action) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !(isOn || state == .starting))) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let breath = isOn ? (sin(t * 1.8) + 1) / 2 : 0
                ZStack {
                    // Свечение вокруг, когда подключено.
                    Circle()
                        .fill(RadialGradient(colors: [Palette.accent.opacity(isOn ? 0.22 + 0.10 * breath : 0), .clear],
                                             center: .center, startRadius: 60, endRadius: 150))
                        .frame(width: 300, height: 300)
                    // Дорожка кольца.
                    Circle().stroke(Palette.border, lineWidth: 6).frame(width: 184, height: 184)
                    // Кольцо состояния.
                    if state == .starting {
                        Circle().trim(from: 0, to: 0.28)
                            .stroke(Palette.brandGradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .frame(width: 184, height: 184)
                            .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 1.2) / 1.2 * 360))
                    } else {
                        Circle()
                            .stroke(isOn ? AnyShapeStyle(AngularGradient(colors: [Palette.indigo, Palette.accent, Palette.cyan, Palette.indigo], center: .center))
                                         : AnyShapeStyle(tint),
                                    lineWidth: 6)
                            .frame(width: 184, height: 184)
                            .opacity(isOn || state == .broken || state == .blockedByVPN ? 1 : 0)
                    }
                    // Сама кнопка.
                    Circle()
                        .fill(isOn ? AnyShapeStyle(Palette.brandGradient)
                                   : AnyShapeStyle(LinearGradient(colors: [Palette.surface2, Palette.surface],
                                                                  startPoint: .top, endPoint: .bottom)))
                        .overlay(Circle().strokeBorder(isOn ? Color.white.opacity(0.25) : Palette.hairline, lineWidth: 1))
                        .frame(width: 148, height: 148)
                        .shadow(color: isOn ? Palette.accent.opacity(0.5) : .black.opacity(0.35), radius: isOn ? 24 : 12, y: 6)
                    Image(systemName: "power")
                        .font(.system(size: 50, weight: .semibold))
                        .foregroundStyle(isOn ? Color.white : (hover ? Palette.silver : Palette.silverDim))
                }
                .frame(width: 300, height: 260)
            }
            .contentShape(Circle().inset(by: 56))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.25), value: state)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Список строк-переходов (обзор)

struct InfoList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Palette.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
    }
}

struct InfoRow: View {
    var icon: String
    var title: String
    var value: String
    var tone: Tone = .idle
    var mono = false
    /// Без действия строка — просто сведения: без стрелки и подсветки.
    var action: (() -> Void)? = nil
    /// Подсветка без мыши — только для снимков экрана.
    var highlighted = false
    @State private var hover = false

    var body: some View {
        if let action {
            Button(action: action) { content(chevron: true) }
                .buttonStyle(.plain)
                .onHover { hover = $0 }
        } else {
            content(chevron: false)
        }
    }

    private func content(chevron: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.accentBright)
                .frame(width: 28, height: 28)
                .background(Palette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title).font(.system(size: 13.5)).foregroundStyle(Palette.silver)
            Spacer(minLength: 12)
            if tone != .idle { Dot(tone: tone) }
            Text(value)
                .font(mono ? .system(size: 13, design: .monospaced) : .system(size: 13.5, weight: .medium))
                .foregroundStyle(Palette.fg).lineLimit(1).truncationMode(.middle)
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.silverFaint)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        // Подсветка — плашка внутри карточки, как в списках macOS: не упирается в рамку
        // и не заходит на разделители соседних строк.
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(hover || highlighted ? Palette.surface2 : .clear)
                .padding(.horizontal, 5).padding(.vertical, 3)
        )
        .animation(.easeOut(duration: 0.12), value: hover)
        .contentShape(Rectangle())
    }
}

struct RowDivider: View {
    var inset: CGFloat = 54
    var body: some View { Rectangle().fill(Palette.border.opacity(0.8)).frame(height: 1).padding(.leading, inset) }
}

// MARK: - Форма в стиле системных настроек: секция с подписью и строки «название — значение»

struct FormSection<Content: View>: View {
    var title: String
    var footer: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6)
                .foregroundStyle(Palette.silverFaint)
                .padding(.leading, 4)
            VStack(spacing: 0) { content }
                .background(Palette.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
            if let footer {
                Text(footer).font(.system(size: 11.5)).foregroundStyle(Palette.silverFaint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

struct FormRow<Content: View>: View {
    var label: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 14) {
            Text(label).font(.system(size: 13)).foregroundStyle(Palette.silver)
                .frame(width: 96, alignment: .leading)
            content
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }
}

/// Поле для формы: заметный фон и рамка; у поля с курсором рамка подсвечивается акцентом.
struct FormFieldStyle: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(Palette.fg)
            .focused($focused)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Palette.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? Palette.accent : Palette.fieldBorder, lineWidth: focused ? 1.5 : 1))
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

extension View {
    func formField() -> some View { modifier(FormFieldStyle()) }
}

// MARK: - Переключатель темы: три сегмента с иконками

struct ThemePicker: View {
    @Binding var selection: ThemeChoice

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ThemeChoice.allCases) { t in
                let on = selection == t
                Button { selection = t } label: {
                    HStack(spacing: 6) {
                        Image(systemName: icon(t)).font(.system(size: 12, weight: .semibold))
                        Text(t.title).font(.system(size: 12.5, weight: on ? .semibold : .medium))
                    }
                    .foregroundStyle(on ? Color.white : Palette.silverDim)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.brandGradient)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Palette.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.fieldBorder))
        .animation(.easeOut(duration: 0.15), value: selection)
    }

    private func icon(_ t: ThemeChoice) -> String {
        switch t {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }
}

// MARK: - Адаптивная раскладка: в широком окне (на весь экран) — две колонки

private struct WideKey: EnvironmentKey { static let defaultValue = false }
private struct PageHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 600 }

extension EnvironmentValues {
    /// Окно широкое (например, на весь экран): страницы раскладываются в две колонки.
    var isWide: Bool {
        get { self[WideKey.self] }
        set { self[WideKey.self] = newValue }
    }
    /// Видимая высота области страницы — чтобы «Обзор» на большом экране вставал по центру.
    var pageHeight: CGFloat {
        get { self[PageHeightKey.self] }
        set { self[PageHeightKey.self] = newValue }
    }
}

/// Две колонки в широком окне, одна под другой — в обычном.
struct Columns<Left: View, Right: View>: View {
    @Environment(\.isWide) private var wide
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 22) { left }.frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 22) { right }.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: 22) {
                left
                right
            }
        }
    }
}

// MARK: - Переключатель типа прокси

struct ProxyTypePicker: View {
    @Binding var selection: ProxyType

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ProxyType.allCases) { t in
                let on = selection == t
                Button { selection = t } label: {
                    Text(t.title).font(.system(size: 12.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.white : Palette.silverDim)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background {
                            if on { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.brandGradient) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Palette.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.fieldBorder))
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}
