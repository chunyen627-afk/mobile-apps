import CoreLocation
import Foundation

/// Resolve a shared pin, never the camera's @latitude,longitude or the user's origin.
struct SharedMapPlace {
    let name: String?
    let coordinate: CLLocationCoordinate2D?
    static func allowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        switch host {
        case "maps.app.goo.gl": return true
        case "goo.gl": return url.path.hasPrefix("/maps/")
        case "www.google.com","google.com","www.google.com.tw","google.com.tw": return url.path == "/maps" || url.path.hasPrefix("/maps/")
        case "maps.google.com","maps.google.com.tw": return true
        default: return false
        }
    }
    static func resolve(_ input: String) async throws -> Self {
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        let detector = try NSDataDetector(types:NSTextCheckingResult.CheckingType.link.rawValue)
        let matches = detector.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap(\.url)
        guard matches.count == 1, let url = matches.first, allowed(url) else { throw URLError(.badURL) }
        if let place = parse(url) { return place }
        guard ["maps.app.goo.gl","goo.gl"].contains(url.host?.lowercased() ?? "") else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false; config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config, delegate: MapRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:url); request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request)
        guard let final = response.url, let place = parse(final) else { throw URLError(.badURL) }
        return place
    }
    static func parse(_ url: URL) -> Self? {
        guard allowed(url), !["maps.app.goo.gl","goo.gl"].contains(url.host),
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else { return nil }
        let items = parts.queryItems ?? []
        func coords(_ s:String) -> CLLocationCoordinate2D? {
            let pair=s.split(separator:",",omittingEmptySubsequences:false)
            guard pair.count == 2,let lat=Double(pair[0].trimmingCharacters(in:.whitespaces)),let lon=Double(pair[1].trimmingCharacters(in:.whitespaces)),
                  lat.isFinite,lon.isFinite,abs(lat)<=90,abs(lon)<=180 else { return nil }
            return .init(latitude:lat,longitude:lon)
        }
        for key in ["destination","query","q"] {
            if let s = items.first(where:{$0.name==key})?.value, !s.isEmpty {
                if let point=coords(s) {return .init(name:nil,coordinate:point)}
                return .init(name:s,coordinate:nil)
            }
        }
        let segments = url.pathComponents
        guard let index = segments.firstIndex(of:"place"),segments.indices.contains(index+1) else { return nil }
        let name=segments[index+1].replacingOccurrences(of:"+",with:" ")
        let pattern = try? NSRegularExpression(pattern:"!3d(-?[0-9]+(?:\\.[0-9]+)?)!4d(-?[0-9]+(?:\\.[0-9]+)?)")
        let path=url.path as NSString
        let matches=pattern?.matches(in:url.path,range:NSRange(location:0,length:path.length)) ?? []
        if matches.count == 1, let match=matches.first,
           let point=coords(path.substring(with:match.range(at:1))+","+path.substring(with:match.range(at:2))) {
            return .init(name:name,coordinate:point)
        }
        guard !name.hasPrefix("@"), !name.hasPrefix("data="), !name.isEmpty else { return nil }
        return .init(name:name,coordinate:coords(name))
    }
}
private final class MapRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(SharedMapPlace.allowed) == true ? request : nil)
    }
}
