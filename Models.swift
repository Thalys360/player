import Foundation
import SwiftUI
import AVFoundation
import UIKit

struct Track: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var artist: String
    var album: String
    var folder: String
    var path: String
    var duration: Double
    var bookmark: Data
}

struct Playlist: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var trackIDs: [UUID] = []
}

enum MetadataReader {
    static func info(_ url: URL) async -> (artist: String?, album: String?, duration: Double) {
        let asset = AVURLAsset(url: url)
        var artist: String?
        var album: String?
        var dur = 0.0
        if let d = try? await asset.load(.duration), d.seconds.isFinite {
            dur = d.seconds
        }
        if let items = try? await asset.load(.commonMetadata) {
            for item in items {
                guard let key = item.commonKey else { continue }
                if key == .commonKeyArtist {
                    artist = try? await item.load(.stringValue)
                } else if key == .commonKeyAlbumName {
                    album = try? await item.load(.stringValue)
                }
            }
        }
        return (artist, album, dur)
    }

    static func artwork(_ url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.commonMetadata) else { return nil }
        for item in items where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue), let img = UIImage(data: data) {
                return img
            }
        }
        return nil
    }
}

final class Library: ObservableObject {
    @Published var tracks: [Track] = []
    @Published var playlists: [Playlist] = []
    @Published var favorites: Set<UUID> = []
    @Published var isImporting = false

    private struct Store: Codable {
        var tracks: [Track]
        var playlists: [Playlist]
        var favorites: [UUID]
    }

    private static let extensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf", "alac"
    ]

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("library.json")
    }

    init() {
        guard let data = try? Data(contentsOf: fileURL),
              let s = try? JSONDecoder().decode(Store.self, from: data) else { return }
        tracks = s.tracks
        playlists = s.playlists
        favorites = Set(s.favorites)
    }

    func save() {
        let s = Store(tracks: tracks, playlists: playlists, favorites: Array(favorites))
        if let data = try? JSONEncoder().encode(s) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: Consultas

    var folders: [String] {
        Array(Set(tracks.map { $0.folder }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func tracks(inFolder f: String) -> [Track] {
        tracks.filter { $0.folder == f }
    }

    func tracks(of p: Playlist) -> [Track] {
        p.trackIDs.compactMap { id in tracks.first(where: { $0.id == id }) }
    }

    var favoriteTracks: [Track] {
        tracks.filter { favorites.contains($0.id) }
    }

    func isFavorite(_ t: Track) -> Bool {
        favorites.contains(t.id)
    }

    // MARK: Alterações

    func toggleFavorite(_ t: Track) {
        if favorites.contains(t.id) {
            favorites.remove(t.id)
        } else {
            favorites.insert(t.id)
        }
        save()
    }

    func addPlaylist(_ name: String) {
        playlists.append(Playlist(name: name))
        save()
    }

    func deletePlaylists(at offsets: IndexSet) {
        playlists.remove(atOffsets: offsets)
        save()
    }

    func add(_ t: Track, to p: Playlist) {
        guard let i = playlists.firstIndex(where: { $0.id == p.id }) else { return }
        if !playlists[i].trackIDs.contains(t.id) {
            playlists[i].trackIDs.append(t.id)
            save()
        }
    }

    func remove(_ t: Track, from p: Playlist) {
        guard let i = playlists.firstIndex(where: { $0.id == p.id }) else { return }
        playlists[i].trackIDs.removeAll { $0 == t.id }
        save()
    }

    func remove(_ t: Track) {
        tracks.removeAll { $0.id == t.id }
        favorites.remove(t.id)
        for i in playlists.indices {
            playlists[i].trackIDs.removeAll { $0 == t.id }
        }
        save()
    }

    // MARK: Importação

    @MainActor
    func importURLs(_ urls: [URL]) async {
        isImporting = true
        let known = Set(tracks.map { $0.path })
        var added: [Track] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            let files = Self.audioFiles(in: url)
            for f in files where !known.contains(f.path) {
                if let t = await Self.makeTrack(f) {
                    added.append(t)
                }
            }
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        tracks.append(contentsOf: added)
        tracks.sort { a, b in
            if a.folder != b.folder {
                return a.folder.localizedStandardCompare(b.folder) == .orderedAscending
            }
            return a.path.localizedStandardCompare(b.path) == .orderedAscending
        }
        save()
        isImporting = false
    }

    private static func audioFiles(in url: URL) -> [URL] {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if isDir.boolValue {
            guard let en = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { return [] }
            var out: [URL] = []
            for case let f as URL in en where extensions.contains(f.pathExtension.lowercased()) {
                out.append(f)
            }
            return out
        }
        return extensions.contains(url.pathExtension.lowercased()) ? [url] : []
    }

    private static func makeTrack(_ url: URL) async -> Track? {
        guard let bm = try? url.bookmarkData() else { return nil }
        let m = await MetadataReader.info(url)
        return Track(
            title: url.deletingPathExtension().lastPathComponent,
            artist: m.artist ?? "",
            album: m.album ?? "",
            folder: url.deletingLastPathComponent().lastPathComponent,
            path: url.path,
            duration: m.duration,
            bookmark: bm
        )
    }
}
