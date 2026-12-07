//
//  EstimateQuestion.swift
//  Loveyaniask
//
//  Tahmin Ustası sorusu (sunucudaki estimate_questions satırı).
//  c: kategori, d: zorluk 1-3, q: soru, a: cevap, u: birim,
//  e: cevaptan sonra okunan açıklama, w: "saçma ama gerçek".
//

import Foundation

nonisolated struct EstimateQuestion: Sendable {
    let c: String
    let d: Int
    let q: String
    let a: Double
    let u: String
    let e: String
    let w: Bool
}
