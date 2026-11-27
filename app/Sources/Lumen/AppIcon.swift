import AppKit
import SwiftUI

/// Иконка приложения: тёмная плитка macOS в холодном фиолетовом, портал тоннеля из трёх арок
/// (индиго → ирис → бирюза, ближе — ярче) и светящаяся точка в конце.
/// Рисуется кодом; build.sh собирает из неё AppIcon.icns.
struct AppIconArt: View {
    var body: some View {
        ZStack {
            // Плитка по сетке macOS: 824 из 1024, непрерывное скругление.
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x221E3D), Color(hex: 0x0B0A14)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    ZStack {
                        RadialGradient(colors: [Palette.accent.opacity(0.38), .clear],
                                       center: UnitPoint(x: 0.5, y: 0.70), startRadius: 0, endRadius: 380)
                        RadialGradient(colors: [Palette.cyan.opacity(0.18), .clear],
                                       center: UnitPoint(x: 0.5, y: 0.74), startRadius: 0, endRadius: 160)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.20), .white.opacity(0.03)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 3)
                )
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 14)

            // Портал: арки уменьшаются и светлеют, как будто уходят вглубь к свету.
            ZStack(alignment: .bottom) {
                Arch().stroke(Palette.indigo.opacity(0.55), style: StrokeStyle(lineWidth: 40, lineCap: .round))
                    .frame(width: 560, height: 520)
                Arch().stroke(Palette.accent.opacity(0.85), style: StrokeStyle(lineWidth: 40, lineCap: .round))
                    .frame(width: 404, height: 392)
                Arch().stroke(LinearGradient(colors: [Palette.accentBright, Palette.cyan],
                                             startPoint: .top, endPoint: .bottom),
                              style: StrokeStyle(lineWidth: 40, lineCap: .round))
                    .frame(width: 248, height: 264)
                    .shadow(color: Palette.accent.opacity(0.7), radius: 18)
                Circle().fill(Color(hex: 0xE4FAFF))
                    .frame(width: 74, height: 74)
                    .shadow(color: Palette.cyan, radius: 24)
                    .shadow(color: Palette.accent.opacity(0.8), radius: 50)
                    .padding(.bottom, 34)
            }
            .frame(width: 600, height: 540, alignment: .bottom)
            .offset(y: 38)

            // Линия пола под порталом.
            Capsule().fill(LinearGradient(colors: [.clear, Palette.accent.opacity(0.35), .clear],
                                          startPoint: .leading, endPoint: .trailing))
                .frame(width: 640, height: 8)
                .offset(y: 314)
        }
        .frame(width: 1024, height: 1024)
    }
}

/// Арка ∩: две стойки и полукруглый свод.
struct Arch: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(center: CGPoint(x: rect.midX, y: rect.minY + r), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

/// Иконка в строке меню: тот же тоннель (две арки и точка), монохромная — macOS сама
/// красит её под светлую или тёмную строку меню.
///   туннель включён — точка залита; выключен — точка пустая; сбой или мешает VPN — точка и «!» сбоку.
enum MenuBarIcon {
    enum Kind { case on, off, problem }

    static func image(_ kind: Kind) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            func arch(_ rect: NSRect, alpha: CGFloat) {
                let r = rect.width / 2
                let p = NSBezierPath()
                p.move(to: NSPoint(x: rect.minX, y: rect.maxY))
                p.line(to: NSPoint(x: rect.minX, y: rect.minY + r))
                p.appendArc(withCenter: NSPoint(x: rect.midX, y: rect.minY + r), radius: r,
                            startAngle: 180, endAngle: 0, clockwise: false)
                p.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
                p.lineWidth = 1.7
                p.lineCapStyle = .round
                NSColor.black.withAlphaComponent(alpha).setStroke()
                p.stroke()
            }

            let dx: CGFloat = kind == .problem ? -1.5 : 0
            arch(NSRect(x: 2.5 + dx, y: 2, width: 13, height: 14), alpha: kind == .on ? 0.55 : 0.45)
            arch(NSRect(x: 5.75 + dx, y: 6, width: 6.5, height: 10), alpha: 1)

            let dot = NSRect(x: 7.4 + dx, y: 10.6, width: 3.2, height: 3.2)
            if kind == .on {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: dot).fill()
            } else {
                let o = NSBezierPath(ovalIn: dot.insetBy(dx: 0.45, dy: 0.45))
                o.lineWidth = 0.9
                NSColor.black.setStroke()
                o.stroke()
            }

            if kind == .problem {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: 17, y: 3, width: 1.9, height: 8), xRadius: 0.95, yRadius: 0.95).fill()
                NSBezierPath(ovalIn: NSRect(x: 17, y: 12.6, width: 1.9, height: 1.9)).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

@MainActor
enum IconExport {
    /// LUMEN_ICON_OUT=/path/icon_1024.png ./Lumen  →  PNG 1024×1024 и выход.
    static func runIfRequested() {
        // Отладка: LUMEN_MENUICON_OUT=/dir → menubar-on/off/problem.png (увеличены в 8 раз).
        if let dir = ProcessInfo.processInfo.environment["LUMEN_MENUICON_OUT"] {
            for (name, kind) in [("on", MenuBarIcon.Kind.on), ("off", .off), ("problem", .problem)] {
                let src = MenuBarIcon.image(kind)
                let big = NSImage(size: NSSize(width: 160, height: 144), flipped: false) { rect in
                    NSColor.white.setFill(); rect.fill()
                    src.draw(in: rect)
                    return true
                }
                if let tiff = big.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("menubar-\(name).png"))
                }
            }
            exit(0)
        }
        guard let path = ProcessInfo.processInfo.environment["LUMEN_ICON_OUT"] else { return }
        let r = ImageRenderer(content: AppIconArt())
        r.scale = 1
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { exit(1) }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { exit(1) }
        exit(0)
    }
}
