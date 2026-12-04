import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0
    @State private var showImporter = false
    @State private var importFolder = false
    @State private var newPlaylist = false
    @State private var playlistName = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    Text("Músicas").tag(0)
                    Text("Pastas").tag(1)
                    Text("Playlists").tag(2)
                    Text("Favoritos").tag(3)
                }
                .pickerStyle(.segmented)
                .padding()

                content
            }
            .navigationTitle("Arquivos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Fechar") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            importFolder = false
                            showImporter = true
                        } label: {
                            Label("Adicionar músicas", systemImage: "music.note")
                        }
                        Button {
                            importFolder = true
                            showImporter = true
                        } label: {
                            Label("Adicionar pasta / pendrive", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: importFolder ? [UTType.folder] : [UTType.audio],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    Task { await library.importURLs(urls) }
                }
            }
            .alert("Nova playlist", isPresented: $newPlaylist) {
                TextField("Nome", text: $playlistName)
                Button("Criar") {
                    let n = playlistName.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty { library.addPlaylist(n) }
                    playlistName = ""
                }
                Button("Cancelar", role: .cancel) { playlistName = "" }
            }
            .overlay {
                if library.isImporting {
                    ProgressView("Importando...")
                        .padding()
                        .background(.ultraThinMaterial)
                        .cornerRadius(12)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case 0:
            TrackList(tracks: library.tracks)
        case 1:
            List {
                ForEach(library.folders, id: \.self) { f in
                    NavigationLink {
                        TrackList(tracks: library.tracks(inFolder: f))
                            .navigationTitle(f)
                    } label: {
                        Label(f, systemImage: "folder")
                    }
                }
            }
            .listStyle(.plain)
        case 2:
            List {
                Button {
                    newPlaylist = true
                } label: {
                    Label("Nova playlist", systemImage: "plus")
                }
                ForEach(library.playlists) { p in
                    NavigationLink {
                        TrackList(tracks: library.tracks(of: p), playlist: p)
                            .navigationTitle(p.name)
                    } label: {
                        Label("\(p.name) (\(p.trackIDs.count))", systemImage: "music.note.list")
                    }
                }
                .onDelete { idx in library.deletePlaylists(at: idx) }
            }
            .listStyle(.plain)
        default:
            TrackList(tracks: library.favoriteTracks)
        }
    }
}

struct TrackList: View {
    let tracks: [Track]
    var playlist: Playlist? = nil

    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var library: Library

    var body: some View {
        if tracks.isEmpty {
            VStack {
                Spacer()
                Text("Nada aqui ainda.\nToque no + para adicionar músicas.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.gray)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        engine.shuffle = false
                        engine.play(tracks: tracks, at: 0)
                    } label: {
                        Label("Tocar", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.gold)
                    .foregroundColor(.black)

                    Button {
                        engine.playShuffled(tracks)
                    } label: {
                        Label("Aleatório", systemImage: "shuffle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.gold)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)

                List {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, playlist: playlist)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                engine.play(tracks: tracks, at: index)
                            }
                    }
                }
                .listStyle(.plain)
            }
        }
    }
}

struct TrackRow: View {
    let track: Track
    var playlist: Playlist? = nil

    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var library: Library

    var body: some View {
        let isCurrent = engine.current?.id == track.id
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(isCurrent ? Color.gold : Color.white)
                    .lineLimit(1)
                Text(track.artist.isEmpty ? track.folder : track.artist)
                    .font(.caption)
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }
            Spacer()
            if library.isFavorite(track) {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundColor(Color.gold)
            }
            Text(fmt(track.duration))
                .font(.caption.monospacedDigit())
                .foregroundColor(.gray)
        }
        .contextMenu {
            Button {
                library.toggleFavorite(track)
            } label: {
                Label(library.isFavorite(track) ? "Remover dos favoritos" : "Favoritar",
                      systemImage: library.isFavorite(track) ? "heart.slash" : "heart")
            }
            Menu("Adicionar à playlist") {
                ForEach(library.playlists) { p in
                    Button(p.name) { library.add(track, to: p) }
                }
            }
            if let p = playlist {
                Button {
                    library.remove(track, from: p)
                } label: {
                    Label("Remover desta playlist", systemImage: "minus.circle")
                }
            }
            Button(role: .destructive) {
                library.remove(track)
            } label: {
                Label("Remover da biblioteca", systemImage: "trash")
            }
        }
    }
}
