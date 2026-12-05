//
//  WordBook.swift
//  Loveyaniask
//
//  Kelime oyunlarının Türkçe sözlüğü (Resources/tr-words.txt, ~57 bin kelime).
//  Kaynak: Türkçe Vikisözlük (CC BY-SA 4.0) + Zemberek sözlüğü (Apache 2.0).
//  Kaba/hakaret etiketli kelimeler çıkarıldı. Kelimeler Türkçe küçük harf,
//  şapkasız, satır başına bir tane. Uygulama içinde bir kez okunur, bellekte kalır.
//

import Foundation

enum WordBook {
    private static var cache: Set<String>?

    /// Sözlük (ilk çağrıda arka planda okunur). Dosya yoksa nil.
    static func load() async -> Set<String>? {
        if let cache { return cache }
        let words = await Task.detached(priority: .userInitiated) { () -> Set<String>? in
            guard let url = Bundle.main.url(forResource: "tr-words", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            var set = Set<String>(minimumCapacity: 60_000)
            for line in text.split(separator: "\n") where !line.isEmpty {
                set.insert(String(line))
            }
            return set
        }.value
        if let words { cache = words }
        return words
    }

    /// Anagram için 7 harfli başlangıç kelimeleri (Resources/tr-anagram.txt):
    /// Vikipedi'de sık geçen, etiketsiz ve içinden en az 15 kelime çıkan kelimeler.
    /// Dosya sıralı; iki telefon aynı sürümde aynı listeyi okur.
    static func anagramSeeds() async -> [String] {
        await Task.detached(priority: .userInitiated) { () -> [String] in
            guard let url = Bundle.main.url(forResource: "tr-anagram", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
            return text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        }.value
    }

    /// Yazılanı sözlük biçimine çevirir: boşluksuz, Türkçe küçük harf, şapkasız.
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        s = s.replacingOccurrences(of: "I", with: "ı").replacingOccurrences(of: "İ", with: "i")
        s = s.lowercased(with: Locale(identifier: "tr_TR"))
        s = s.replacingOccurrences(of: "â", with: "a")
            .replacingOccurrences(of: "î", with: "i")
            .replacingOccurrences(of: "û", with: "u")
        return s
    }

    /// Türkçe büyük harf (i → İ, ı → I).
    static func upper(_ text: String) -> String {
        text.uppercased(with: Locale(identifier: "tr_TR"))
    }
}
