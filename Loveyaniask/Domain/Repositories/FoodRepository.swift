//
//  FoodRepository.swift
//  Loveyaniask
//

import Foundation

protocol FoodRepository: AnyObject {
    /// Son oturum + o oturumdaki kaydırmalar (gerçek zamanlı).
    func observe(_ onChange: @escaping (FoodSession?, [FoodSwipe]) -> Void)
    /// Yeni oturum (açık olanı kapatır).
    func start(latitude: Double, longitude: Double, places: [FoodPlace]) async throws -> FoodSession
    /// Kaydır; bu kaydırmayla eşleşme olduysa true.
    func swipe(session: UUID, index: Int, liked: Bool) async throws -> Bool
    func close(session: UUID) async throws
}
