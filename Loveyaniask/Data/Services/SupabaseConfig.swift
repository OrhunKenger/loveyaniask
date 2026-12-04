//
//  SupabaseConfig.swift
//  Loveyaniask
//
//  Supabase bağlantı bilgileri. Repo herkese açık olduğu için değerler burada
//  YAZILI DEĞİL: Codemagic build sırasında "Supabase ayarları" adımı
//  (codemagic.yaml) yer tutucuları SUPABASE_URL / SUPABASE_ANON_KEY ortam
//  değişkenleriyle doldurur. Yer tutucu kalırsa build o adımda durur.
//

import Foundation
import Supabase

enum SupabaseConfig {
    static let urlString = "__SUPABASE_URL__"
    static let anonKey = "__SUPABASE_ANON_KEY__"
}

/// Uygulamanın tek Supabase istemcisi (oturum Keychain'de kalıcı).
enum SupabaseService {
    static let client: SupabaseClient = {
        guard let url = URL(string: SupabaseConfig.urlString), url.scheme == "https" else {
            fatalError("Supabase ayarları build sırasında doldurulmamış (codemagic.yaml → Supabase ayarları)")
        }
        return SupabaseClient(supabaseURL: url, supabaseKey: SupabaseConfig.anonKey)
    }()
}
