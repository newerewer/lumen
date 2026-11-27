import AppKit
import SwiftUI

/// Схема «Как это работает» для README: рисуется тем же кодом и цветами, что интерфейс.
///   LUMEN_DIAGRAM_OUT=/dir ./Lumen  →  how-it-works-dark.png и how-it-works-light.png
struct HowItWorksDiagram: View {
    static let size = CGSize(width: 960, height: 440)

    private struct App { let icon: String; let name: String; let proxied: Bool }
    private let apps: [App] = [
        App(icon: "chevron.left.forwardslash.chevron.right", name: "VS Code и Claude Code", proxied: true),
        App(icon: "sparkle", name: "Claude Desktop", proxied: true),
        App(icon: "terminal", name: "Терминал и CLI", proxied: true),
        App(icon: "network", name: "Любой запрос к Anthropic", proxied: true),
        App(icon: "safari", name: "Браузер, банки, остальное", proxied: false),
    ]

    // Геометрия (в точках).
    private let left = CGRect(x: 24, y: 24, width: 300, height: 304)
    private let node = CGRect(x: 384, y: 128, width: 196, height: 120)
    private let proxy = CGRect(x: 640, y: 52, width: 296, height: 112)
    private let direct = CGRect(x: 640, y: 212, width: 296, height: 112)
    private func rowY(_ i: Int) -> CGFloat { left.minY + 76 + CGFloat(i) * 48 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.bg)
            RadialGradient(colors: [Palette.accent.opacity(0.14), .clear],
                           center: UnitPoint(x: 0.75, y: 0.3), startRadius: 0, endRadius: 420)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            connectors

            // Ваш Mac: приложения.
            panel(left) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "laptopcomputer").font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.silverDim)
                        Text("Ваш Mac").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.fg)
                    }
                    .padding(.bottom, 18)
                    ForEach(Array(apps.enumerated()), id: \.offset) { _, a in
                        HStack(spacing: 10) {
                            Image(systemName: a.icon).font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(a.proxied ? Palette.accentBright : Palette.silverFaint)
                                .frame(width: 30, height: 30)
                                .background((a.proxied ? Palette.accent.opacity(0.14) : Palette.surface2),
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text(a.name).font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(a.proxied ? Palette.fg : Palette.silverDim)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 48)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 18)
            }

            // Узел Lumen.
            panel(node, glow: true) {
                VStack(spacing: 8) {
                    LumenMark(size: 46)
                    Text("Lumen").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.fg)
                    Text("туннель sing-box").font(.system(size: 11.5)).foregroundStyle(Palette.silverDim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Через прокси.
            panel(proxy, accent: true) {
                destination(icon: "globe", title: "Ваш прокси",
                            subtitle: "SOCKS5 или HTTP —\nAnthropic видит IP прокси", tint: Palette.accentBright)
            }

            // Напрямую.
            panel(direct) {
                destination(icon: "arrow.up.right", title: "Напрямую",
                            subtitle: "как будто Lumen нет —\nбез задержек и чужой страны", tint: Palette.silverDim)
            }

            // Kill switch.
            HStack(spacing: 14) {
                Image(systemName: "shield.lefthalf.filled").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.loss)
                    .frame(width: 40, height: 40)
                    .background(Palette.loss.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Kill switch").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Text("Прямой выход к Anthropic с вашего IP заблокирован файрволом macOS — даже если туннель выключен или прокси упал.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.silverDim)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(width: 912, height: 72)
            .background(Palette.loss.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.loss.opacity(0.35)))
            .offset(x: 24, y: 348)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    // MARK: линии

    private var connectors: some View {
        Canvas { ctx, _ in
            let brand = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [Palette.indigo, Palette.accent, Palette.cyan]),
                startPoint: CGPoint(x: left.maxX, y: 0), endPoint: CGPoint(x: proxy.minX, y: 0))
            let gray = GraphicsContext.Shading.color(Palette.borderStrong)

            func curve(_ a: CGPoint, _ b: CGPoint) -> Path {
                var p = Path()
                p.move(to: a)
                let dx = (b.x - a.x) * 0.55
                p.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y), control2: CGPoint(x: b.x - dx, y: b.y))
                return p
            }

            for i in 0..<apps.count {
                let a = CGPoint(x: left.maxX, y: rowY(i))
                if apps[i].proxied {
                    let b = CGPoint(x: node.minX, y: node.midY - 26 + CGFloat(i) * 10)
                    ctx.stroke(curve(a, b), with: brand, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                } else {
                    let b = CGPoint(x: node.minX, y: node.maxY - 18)
                    ctx.stroke(curve(a, b), with: gray, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 5]))
                }
            }
            ctx.stroke(curve(CGPoint(x: node.maxX, y: node.midY - 14), CGPoint(x: proxy.minX, y: proxy.midY)),
                       with: brand, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            ctx.stroke(curve(CGPoint(x: node.maxX, y: node.midY + 22), CGPoint(x: direct.minX, y: direct.midY)),
                       with: gray, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 6]))

            for p in [CGPoint(x: proxy.minX, y: proxy.midY), CGPoint(x: direct.minX, y: direct.midY)] {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)),
                         with: p.y == proxy.midY ? .color(Palette.cyan) : gray)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    // MARK: детали

    private func panel<C: View>(_ r: CGRect, glow: Bool = false, accent: Bool = false,
                                @ViewBuilder _ content: () -> C) -> some View {
        content()
            .frame(width: r.width, height: r.height, alignment: .topLeading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(accent ? AnyShapeStyle(Palette.brandGradient) : AnyShapeStyle(Palette.hairline),
                                  lineWidth: accent ? 1.5 : 1)
            )
            .shadow(color: glow ? Palette.accent.opacity(0.35) : .clear, radius: 24)
            .offset(x: r.minX, y: r.minY)
    }

    private func destination(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.fg)
                Text(subtitle).font(.system(size: 12.5)).foregroundStyle(Palette.silverDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(maxHeight: .infinity)
    }
}

@MainActor
enum DiagramExport {
    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["LUMEN_DIAGRAM_OUT"] else { return }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
                let r = ImageRenderer(content: HowItWorksDiagram()
                    .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light))
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: out.appendingPathComponent("how-it-works-\(name).png"))
                }
            }
        }
        exit(0)
    }
}

/// Превью репозитория для GitHub (Settings → Social preview), 1280×640.
///   LUMEN_SOCIAL_OUT=/файл.png LUMEN_SOCIAL_SHOT=/скриншот.png ./Lumen
struct SocialCard: View {
    static let size = CGSize(width: 1280, height: 640)
    var screenshot: NSImage?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(hex: 0x07080D)
            RadialGradient(colors: [Color(hex: 0x907BF8).opacity(0.38), .clear],
                           center: UnitPoint(x: 0.78, y: 0.35), startRadius: 0, endRadius: 620)
            RadialGradient(colors: [Color(hex: 0x4CD1EE).opacity(0.14), .clear],
                           center: UnitPoint(x: 0.05, y: 1.0), startRadius: 0, endRadius: 520)

            // Скриншот приложения справа, слегка выходит за край.
            if let screenshot {
                Image(nsImage: screenshot).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 640)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1.5))
                    .shadow(color: Color(hex: 0x907BF8).opacity(0.45), radius: 50)
                    .shadow(color: .black.opacity(0.6), radius: 30, y: 20)
                    .offset(x: 700, y: 100)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 22) {
                    AppIconArt().scaleEffect(120 / 824).frame(width: 120, height: 120)
                    Text("Lumen").font(.system(size: 92, weight: .heavy)).foregroundStyle(.white)
                        .tracking(-2)
                }
                Text("Claude, VS Code и терминал —")
                    .font(.system(size: 36, weight: .bold)).foregroundStyle(.white)
                    .padding(.top, 34)
                Text("через ваш прокси.")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: 0x5B7BF0), Color(hex: 0xA996FF), Color(hex: 0x4CD1EE)],
                                                    startPoint: .leading, endPoint: .trailing))
                Text("Остальное — напрямую. С kill switch.")
                    .font(.system(size: 26, weight: .medium)).foregroundStyle(Color(hex: 0xB9BAC6))
                    .padding(.top, 12)
                HStack(spacing: 8) {
                    ForEach(["Kill switch", "SOCKS5 · HTTP", "macOS 14+", "Open source"], id: \.self) { t in
                        Text(t).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(hex: 0xD9D2FF))
                            .padding(.horizontal, 13).padding(.vertical, 8)
                            .background(Color(hex: 0x907BF8).opacity(0.16), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color(hex: 0x907BF8).opacity(0.45), lineWidth: 1))
                    }
                }
                .padding(.top, 34)
            }
            .padding(.leading, 72).padding(.top, 78)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }
}

@MainActor
enum SocialExport {
    static func runIfRequested() {
        guard let out = ProcessInfo.processInfo.environment["LUMEN_SOCIAL_OUT"] else { return }
        let shot = ProcessInfo.processInfo.environment["LUMEN_SOCIAL_SHOT"].flatMap { NSImage(contentsOfFile: $0) }
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            let r = ImageRenderer(content: SocialCard(screenshot: shot).environment(\.colorScheme, .dark))
            r.scale = 1
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: out))
            }
        }
        exit(0)
    }
}
