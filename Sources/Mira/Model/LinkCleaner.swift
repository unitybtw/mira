import AppKit

/// Paylaşılan bağlantılardan yalnızca takip için eklenen parçaları (utm_source, fbclid, gclid…) çıkarır.
/// Sayfanın ne göstereceğini belirleyen hiçbir parça silinmez; adresin geri kalanı harfi harfine korunur.
enum LinkCleaner {
    private static let trackers: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "wbraid", "gbraid", "msclkid", "yclid", "twclid", "ttclid", "li_fat_id",
        "igshid", "igsh", "mc_cid", "mc_eid", "mkt_tok", "_hsenc", "_hsmi", "vero_id", "vero_conv", "oly_anon_id", "oly_enc_id",
        "rb_clickid", "s_cid", "_openstat", "ml_subscriber", "ml_subscriber_hash",
    ]

    /// Kısa adlar başka sitelerde anlamlı olabilir; yalnızca takip için kullanıldıkları sitelerde silinir.
    private static let siteTrackers: [(hosts: Set<String>, names: Set<String>)] = [
        (["youtube.com", "youtu.be", "music.youtube.com", "m.youtube.com"], ["si", "pp"]),
        (["open.spotify.com"], ["si"]),
        (["x.com", "twitter.com", "mobile.twitter.com"], ["s", "t"]),
    ]

    static func clean(_ url: URL) -> URL {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.percentEncodedQueryItems, !items.isEmpty else { return url }
        var host = url.host()?.lowercased() ?? ""
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let siteNames = siteTrackers.first { $0.hosts.contains(host) }?.names ?? []
        let kept = items.filter { item in
            let name = item.name.lowercased()
            return !(name.hasPrefix("utm_") || trackers.contains(name) || siteNames.contains(name))
        }
        guard kept.count != items.count else { return url }
        components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return components.url ?? url
    }

    /// Ayar kapalıysa adres olduğu gibi kalır.
    @MainActor
    static func forSharing(_ url: URL) -> URL {
        Preferences.shared.cleansCopiedLinks ? clean(url) : url
    }
}
