//
//  AppColors.swift
//  Loveyaniask
//
//  Uygulamanın renk paleti tek yerden yönetilir.
//  Tema: GÜN BATIMI — koyu erik zemin, mercan → şeftali → kayısı aksan,
//  krem metin, polaroid kâğıdı. (Onaylı HTML taslaklarıyla aynı değerler:
//  01 Projeler/loveyaniask/taslaklar/*.html)
//

import SwiftUI

enum AppColors {
    // MARK: - Gün batımı aksanları
    static let coral = Color(hex: "FF6F7D")
    static let peach = Color(hex: "FF9F7A")
    static let apricot = Color(hex: "FFC98B")
    /// Şevval tarafının vurgu rengi (oyun skorları vb.).
    static let lilac = Color(hex: "C58BD8")

    // MARK: - Koyu zeminler
    static let plum = Color(hex: "1B1020")
    static let rose = Color(hex: "7A2F4F")
    static let violet = Color(hex: "43224F")

    // MARK: - Kâğıt (polaroid, bilet) ve üstündeki mürekkep
    static let paper = Color(hex: "FDF6EF")
    static let ink = Color(hex: "3A1426")
    static let inkSoft = Color(hex: "9A5A6C")

    // MARK: - Eski adlar (uygulamanın geri kalanı bunları kullanıyor)
    /// Ana vurgu — mercan.
    static let primary = coral
    /// İkincil vurgu — gül (gradyanlar için).
    static let secondary = rose
    /// Zarif vurgu — kayısı.
    static let gold = apricot

    /// Ekran arka planı — erik.
    static let background = plum
    /// Biraz yükseltilmiş zemin.
    static let backgroundElevated = Color(hex: "24152B")
    /// Kart / yüzey tabanı (koyu).
    static let surface = Color(hex: "2A1A30")

    // MARK: - Cam yüzey (krem overlay)
    static let glassFill = Color(.sRGB, red: 1, green: 245 / 255, blue: 238 / 255, opacity: 0.07)
    static let glassStroke = Color(.sRGB, red: 1, green: 245 / 255, blue: 238 / 255, opacity: 0.14)

    // MARK: - Metin
    /// Ana metin — krem.
    static let textPrimary = Color(hex: "FFF5EE")
    /// İkincil metin — %62 krem.
    static let textSecondary = Color(.sRGB, red: 1, green: 245 / 255, blue: 238 / 255, opacity: 0.62)
    /// Üçüncül / en soluk metin — %38 krem.
    static let textTertiary = Color(.sRGB, red: 1, green: 245 / 255, blue: 238 / 255, opacity: 0.38)

    // MARK: - Regl takvimi renkleri (koyuya uyarlı)
    static let period = Color(hex: "E86A8A")
    static let fertile = Color(hex: "7FA0D8")
    static let ovulation = Color(hex: "7E6BF0")

    // MARK: - Gradyanlar
    /// Gün batımı: mercan → şeftali → kayısı (buton, sayaç, vurgular).
    static var sunsetGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: coral, location: 0),
                .init(color: peach, location: 0.55),
                .init(color: apricot, location: 1)
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
    /// Eski ad — artık gün batımı gradyanı.
    static var accentGradient: LinearGradient { sunsetGradient }
    /// Ekran arka plan gradyanı (erik → koyu).
    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [Color(hex: "22132A"), plum, Color(hex: "120A16")],
                       startPoint: .top, endPoint: .bottom)
    }
}
