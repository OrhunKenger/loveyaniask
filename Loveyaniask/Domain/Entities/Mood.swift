//
//  Mood.swift
//  Loveyaniask
//
//  Ruh halleri: gündelik, gerçek haller; sade ikon + Türkçe etiket.
//  NOT: rawValue'lar veritabanında saklanır, DEĞİŞTİRİLMEZ. Seçiciden kalkan
//  eski haller takvimde eski kayıtlar için görünmeye devam eder.
//

import SwiftUI

enum Mood: String, CaseIterable, Codable, Identifiable {
    // İyi
    case chill, calm, content, happy, joyful, relieved, feelingGood
    // Enerji
    case energetic, motivated, focused, disciplined, productive, ambitious, hyperactive
    // Düşük
    case tired, sleepy, cantGetUp, lazy, exhausted, weak, unmotivated
    // Zihin
    case mindFull, absent, thoughtful, confused, unsure, blank
    // Gergin
    case stressed, nervous, irritated, overwhelmed, restless, impatient, anxious
    // Duygusal
    case down, lowSpirits, sad, hurt, lonely, tearful, emotional
    // Biz
    case longing, wantHug, thinkingOfYou, wantAttention, romantic, wantToBeWithYou
    // Beden
    case sick, inPain, hungry, nauseous, period

    // Eski (seçicide yok; geçmiş kayıtlar için)
    case loved, excited, angry, affectionate, proud, shy, surprised, neutral, bored
    case resentful, melting, wild, playful, pampered, passionate, connected
    case tranquil, satisfied, curious, disappointed, shocked, safe

    var id: String { rawValue }

    // MARK: - Gruplar (seçici)

    enum Group: String, CaseIterable, Identifiable {
        case good, energy, low, mind, tense, emotional, us, body

        var id: String { rawValue }

        var title: String {
            switch self {
            case .good: return "İyi"
            case .energy: return "Enerji"
            case .low: return "Düşük"
            case .mind: return "Zihin"
            case .tense: return "Gergin"
            case .emotional: return "Duygusal"
            case .us: return "Biz"
            case .body: return "Beden"
            }
        }

        var tint: Color {
            switch self {
            case .good: return Color(hex: "FFC98B")
            case .energy: return Color(hex: "FF9F5A")
            case .low: return Color(hex: "A99BC9")
            case .mind: return Color(hex: "8FB8E8")
            case .tense: return Color(hex: "FF6F6F")
            case .emotional: return Color(hex: "7FA0D8")
            case .us: return Color(hex: "FF7FA8")
            case .body: return Color(hex: "8CCFAE")
            }
        }

        var moods: [Mood] {
            switch self {
            case .good: return [.chill, .calm, .content, .happy, .joyful, .relieved, .feelingGood]
            case .energy: return [.energetic, .motivated, .focused, .disciplined, .productive, .ambitious, .hyperactive]
            case .low: return [.tired, .sleepy, .cantGetUp, .lazy, .exhausted, .weak, .unmotivated]
            case .mind: return [.mindFull, .absent, .thoughtful, .confused, .unsure, .blank]
            case .tense: return [.stressed, .nervous, .irritated, .overwhelmed, .restless, .impatient, .anxious]
            case .emotional: return [.down, .lowSpirits, .sad, .hurt, .lonely, .tearful, .emotional]
            case .us: return [.longing, .wantHug, .thinkingOfYou, .wantAttention, .romantic, .wantToBeWithYou]
            case .body: return [.sick, .inPain, .hungry, .nauseous, .period]
            }
        }
    }

    /// Eski haller hangi gruba renk olarak benzer.
    var group: Group {
        if let g = Group.allCases.first(where: { $0.moods.contains(self) }) { return g }
        switch self {
        case .loved, .affectionate, .passionate, .connected, .pampered: return .us
        case .excited, .wild, .playful, .proud: return .energy
        case .angry, .resentful, .shocked: return .tense
        case .disappointed, .melting: return .emotional
        case .shy, .surprised, .curious: return .mind
        case .neutral, .bored: return .low
        default: return .good
        }
    }

    var tint: Color { group.tint }

    // MARK: - Görünüm

    var label: String {
        switch self {
        case .chill: return "Chill"
        case .calm: return "Huzurlu"
        case .content: return "Keyifli"
        case .happy: return "Mutlu"
        case .joyful: return "Neşeli"
        case .relieved: return "Hafiflemiş"
        case .feelingGood: return "Kendimi iyi hissediyorum"
        case .energetic: return "Enerjik"
        case .motivated: return "Motive"
        case .focused: return "Odaklı"
        case .disciplined: return "Disiplin modundayım"
        case .productive: return "Üretken"
        case .ambitious: return "Hırslı"
        case .hyperactive: return "Kıpır kıpır"
        case .tired: return "Yorgun"
        case .sleepy: return "Uykum var"
        case .cantGetUp: return "Yataktan çıkasım yok"
        case .lazy: return "Tembel"
        case .exhausted: return "Bitkin"
        case .weak: return "Halsiz"
        case .unmotivated: return "Hiçbir şey yapasım yok"
        case .mindFull: return "Kafam dolu"
        case .absent: return "Dalgın"
        case .thoughtful: return "Düşünceli"
        case .confused: return "Karışık"
        case .unsure: return "Kararsız"
        case .blank: return "Boş boş"
        case .stressed: return "Stresli"
        case .nervous: return "Gergin"
        case .irritated: return "Sinirli"
        case .overwhelmed: return "Bunalmış"
        case .restless: return "Huzursuz"
        case .impatient: return "Tahammülsüz"
        case .anxious: return "Kaygılı"
        case .down: return "Canım sıkkın"
        case .lowSpirits: return "Moralim bozuk"
        case .sad: return "Hüzünlü"
        case .hurt: return "Kırgın"
        case .lonely: return "Yalnız hissediyorum"
        case .tearful: return "Ağlayasım var"
        case .emotional: return "Duygusal"
        case .longing: return "Özledim"
        case .wantHug: return "Sarılasım var"
        case .thinkingOfYou: return "Seni düşünüyorum"
        case .wantAttention: return "İlgi istiyorum"
        case .romantic: return "Romantik"
        case .wantToBeWithYou: return "Yanında olmak istiyorum"
        case .sick: return "Hastayım"
        case .inPain: return "Ağrım var"
        case .hungry: return "Açım"
        case .nauseous: return "Midem bulanık"
        case .period: return "Regl dönemindeyim"
        case .loved: return "Aşık"
        case .excited: return "Heyecanlı"
        case .angry: return "Kızgın"
        case .affectionate: return "Sevecen"
        case .proud: return "Gururlu"
        case .shy: return "Utangaç"
        case .surprised: return "Şaşkın"
        case .neutral: return "Nötr"
        case .bored: return "Sıkılmış"
        case .resentful: return "Küskün"
        case .melting: return "Eriyorum"
        case .wild: return "Çılgın"
        case .playful: return "Komik"
        case .pampered: return "Şımarık"
        case .passionate: return "Tutkulu"
        case .connected: return "Bağlı"
        case .tranquil: return "Sakin"
        case .satisfied: return "Tatmin olmuş"
        case .curious: return "Meraklı"
        case .disappointed: return "Hayal kırıklığı"
        case .shocked: return "Şok olmuş"
        case .safe: return "Güvende"
        }
    }

    /// SF Symbol adı.
    var symbol: String {
        switch self {
        case .chill: return "beach.umbrella"
        case .calm: return "leaf"
        case .content: return "cup.and.saucer"
        case .happy: return "sun.max"
        case .joyful: return "sparkles"
        case .relieved: return "wind"
        case .feelingGood: return "hand.thumbsup"
        case .energetic: return "bolt"
        case .motivated: return "flame"
        case .focused: return "scope"
        case .disciplined: return "checklist"
        case .productive: return "chart.line.uptrend.xyaxis"
        case .ambitious: return "trophy"
        case .hyperactive: return "figure.run"
        case .tired: return "battery.25"
        case .sleepy: return "moon.zzz"
        case .cantGetUp: return "bed.double"
        case .lazy: return "sofa"
        case .exhausted: return "battery.0"
        case .weak: return "tortoise"
        case .unmotivated: return "minus.circle"
        case .mindFull: return "brain.head.profile"
        case .absent: return "cloud"
        case .thoughtful: return "ellipsis.bubble"
        case .confused: return "questionmark.circle"
        case .unsure: return "arrow.left.arrow.right"
        case .blank: return "circle.dotted"
        case .stressed: return "exclamationmark.triangle"
        case .nervous: return "waveform.path"
        case .irritated: return "cloud.bolt"
        case .overwhelmed: return "tornado"
        case .restless: return "arrow.triangle.2.circlepath"
        case .impatient: return "hourglass"
        case .anxious: return "waveform.path.ecg"
        case .down: return "cloud.drizzle"
        case .lowSpirits: return "arrow.down.circle"
        case .sad: return "cloud.rain"
        case .hurt: return "heart.slash"
        case .lonely: return "person"
        case .tearful: return "drop"
        case .emotional: return "theatermasks"
        case .longing: return "heart.text.square"
        case .wantHug: return "figure.2.arms.open"
        case .thinkingOfYou: return "heart.circle"
        case .wantAttention: return "hand.raised"
        case .romantic: return "wineglass"
        case .wantToBeWithYou: return "person.2"
        case .sick: return "cross.case"
        case .inPain: return "bandage"
        case .hungry: return "fork.knife"
        case .nauseous: return "pills"
        case .period: return "calendar.circle"
        case .loved: return "heart.fill"
        case .excited: return "star"
        case .angry: return "cloud.bolt.rain"
        case .affectionate: return "heart"
        case .proud: return "medal"
        case .shy: return "eye.slash"
        case .surprised: return "exclamationmark.circle"
        case .neutral: return "minus"
        case .bored: return "zzz"
        case .resentful: return "arrow.uturn.left"
        case .melting: return "thermometer.sun"
        case .wild: return "sparkles"
        case .playful: return "face.smiling"
        case .pampered: return "crown"
        case .passionate: return "flame.fill"
        case .connected: return "link"
        case .tranquil: return "leaf"
        case .satisfied: return "checkmark.seal"
        case .curious: return "magnifyingglass"
        case .disappointed: return "hand.thumbsdown"
        case .shocked: return "exclamationmark.2"
        case .safe: return "shield"
        }
    }
}

/// Ruh hali ikonu: grup renginde yumuşak daire içinde sade sembol.
struct MoodIcon: View {
    let mood: Mood?
    var size: CGFloat = 40

    var body: some View {
        let tint = mood?.tint ?? AppColors.textTertiary
        ZStack {
            Circle()
                .fill(tint.opacity(mood == nil ? 0.08 : 0.2))
            Circle()
                .stroke(tint.opacity(0.35), lineWidth: 1)
            Image(systemName: mood?.symbol ?? "circle.dashed")
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: size, height: size)
    }
}
