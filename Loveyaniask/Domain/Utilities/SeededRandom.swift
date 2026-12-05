//
//  SeededRandom.swift
//  Loveyaniask
//
//  Tohumlu rastgele sayı üreticisi (SplitMix64). Aynı tohum iki telefonda
//  aynı sırayı verir: sorular, harfler, şifreler iki tarafta birebir aynı çıkar.
//  Swift'in kendi `shuffled(using:)` / `randomElement(using:)` ile kullanılır.
//

import Foundation

nonisolated struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    /// Aynı maçtan farklı amaçlar için bağımsız diziler (ör. tur 1, tur 2).
    init(seed: UInt64, stream: UInt64) {
        state = seed &+ stream &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
