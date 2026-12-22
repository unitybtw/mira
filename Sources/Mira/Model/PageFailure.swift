import Foundation
import Network
import WebKit

/// Açılamayan sayfa: ne olduğu ve kullanıcının ne yapabileceği.
struct PageFailure: Equatable, Identifiable {
    enum Kind: Equatable {
        case offline, notFound, timeout, unreachable, certificate, handshake, redirects, blocked, stopped, crashed, other
    }

    /// Aynı sayfa yeniden denenip yine açılamazsa ekran bunu yeni bir sonuç olarak gösterir.
    let id = UUID()
    let date = Date()
    let url: URL
    let kind: Kind
    /// Hata bildirirken işe yarayan teknik kod ("NSURLErrorDomain −1003").
    var code: String?
    private var detail: String?

    init(url: URL, kind: Kind) {
        self.url = url
        self.kind = kind
    }

    /// Kullanıcıyı ilgilendirmeyen durumlarda nil: yerini yeni gezinme aldı, indirmeye dönüştü ya da eklenti üstlendi.
    init?(error: Error, attempted: URL?) {
        let error = error as NSError
        guard let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? attempted else { return nil }

        let kind: Kind
        switch (error.domain, error.code) {
        case (NSURLErrorDomain, NSURLErrorCancelled): return nil
        // 102: yanıt indirmeye dönüştü ya da ilke gezinmeyi durdurdu. 204: içerik bir eklentiye verildi.
        case ("WebKitErrorDomain", 102), ("WebKitErrorDomain", 204): return nil
        case ("WebKitErrorDomain", 104): kind = .blocked
        case (NSURLErrorDomain, NSURLErrorNotConnectedToInternet), (NSURLErrorDomain, NSURLErrorDataNotAllowed): kind = .offline
        case (NSURLErrorDomain, NSURLErrorCannotFindHost), (NSURLErrorDomain, NSURLErrorDNSLookupFailed): kind = .notFound
        case (NSURLErrorDomain, NSURLErrorTimedOut): kind = .timeout
        case (NSURLErrorDomain, NSURLErrorCannotConnectToHost), (NSURLErrorDomain, NSURLErrorNetworkConnectionLost): kind = .unreachable
        case (NSURLErrorDomain, NSURLErrorSecureConnectionFailed): kind = .handshake
        case (NSURLErrorDomain, NSURLErrorServerCertificateHasBadDate), (NSURLErrorDomain, NSURLErrorServerCertificateUntrusted),
             (NSURLErrorDomain, NSURLErrorServerCertificateHasUnknownRoot), (NSURLErrorDomain, NSURLErrorServerCertificateNotYetValid):
            kind = .certificate
        case (NSURLErrorDomain, NSURLErrorHTTPTooManyRedirects): kind = .redirects
        default: kind = .other
        }
        self.init(url: url, kind: kind)
        code = "\(error.domain) \(error.code)"
        detail = error.localizedDescription
    }

    var host: String {
        guard let host = url.host(), !host.isEmpty else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var icon: String {
        switch kind {
        case .offline: "wifi.slash"
        case .notFound: "questionmark.circle"
        case .timeout: "clock"
        case .unreachable, .other: "network.slash"
        case .certificate, .handshake: "lock.slash"
        case .redirects: "arrow.triangle.2.circlepath"
        case .blocked: "hand.raised"
        case .stopped: "pause.circle"
        case .crashed: "exclamationmark.triangle"
        }
    }

    var title: String {
        switch kind {
        case .offline: "You're offline"
        case .notFound: "Can't find \(host)"
        case .timeout: "\(host) took too long to respond"
        case .unreachable: "Can't connect to \(host)"
        case .certificate: "The connection to \(host) isn't secure"
        case .handshake: "\(host) didn't make a secure connection"
        case .redirects: "\(host) keeps redirecting"
        case .blocked: "Mira's ad blocker stopped this page"
        case .stopped: "Loading stopped"
        case .crashed: "This page stopped working"
        case .other: "Can't open this page"
        }
    }

    var message: String {
        switch kind {
        case .offline: "Check your Wi-Fi or cable. The page opens by itself when you're back online."
        case .notFound: "Check the address for typos, or search for it instead."
        case .timeout: "The site may be busy or down. Try again in a moment."
        case .unreachable: "The server refused or dropped the connection. The site may be down."
        case .certificate:
            "Its certificate is expired or doesn't belong to this site. Someone could be trying to read what you send, so Mira didn't open it."
        case .handshake: "The site may only support unencrypted connections, or its security settings are broken."
        case .redirects: "It sends the page in a loop. Deleting this site's cookies from the lock icon in the address bar often fixes it."
        case .blocked: "The address is on the blocker's list. You can turn the blocker off for just this site."
        case .stopped: "\(host) didn't finish loading."
        case .crashed: "It crashed twice in a row, so Mira stopped reloading it."
        case .other: detail ?? "Something went wrong while loading \(host)."
        }
    }

    /// Şifreli sürümü hiç yanıt vermeyen site için http adresi. Sertifika hatasında bilerek önerilmez:
    /// orada sorun sitenin eski olması değil, bağlantının güvenilmez olmasıdır.
    var unencryptedURL: URL? {
        guard kind == .handshake || kind == .unreachable, url.scheme?.lowercased() == "https" else { return nil }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = "http"
        if components?.port == 443 { components?.port = nil }
        return components?.url
    }
}

/// Mac'in internete bağlı olup olmadığı. Yalnızca hata ekranı kullanır: bağlantı gelince sayfa kendiliğinden açılır.
@MainActor
final class Connectivity: ObservableObject {
    static let shared = Connectivity()
    @Published private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in
                if Connectivity.shared.isOnline != online { Connectivity.shared.isOnline = online }
            }
        }
        monitor.start(queue: DispatchQueue(label: "dev.mira.connectivity"))
    }
}
