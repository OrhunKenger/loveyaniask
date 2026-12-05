//
//  TriviaQuestion.swift
//  Loveyaniask
//
//  Soru havuzundan bir maça seçilmiş soru. Aynı maçta iki telefon da aynı
//  soruları aynı sırayla alır (seçimi sunucu yapar).
//

import Foundation

struct TriviaQuestion: Identifiable, Equatable {
    let id: UUID
    /// Maçtaki sırası (1'den başlar).
    let order: Int
    let statement: String
    let answer: Bool
    let explanation: String
    let category: String?
}
