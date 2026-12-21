import PhotosUI
import SwiftUI

struct LibraryLandingView: View {
    @Bindable var store: MediaLibraryStore
    @Binding var photo: PhotosPickerItem?
    let onImport: () -> Void
    let onExample: () -> Void
    let onCompatibility: (MediaItem) -> Void
    let onBrowse: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "film.stack").font(.system(size: 48)).foregroundStyle(.mint)
            Text("Your video workspace").font(.title2.weight(.semibold))
            // Match the checked-in archive pin without loading the legacy version API on launch.
            Text("Bundled FFmpeg 9.1 · native editing ready")
                .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("ffmpegVersion")
            Text(store.status).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let item = store.pendingCompatibility {
                Button("Preview with FFmpeg and inspect with FFprobe") { onCompatibility(item) }
            }
            PhotosPicker(selection: $photo, matching: .videos, preferredItemEncoding: .current) {
                Label("Import from Photos", systemImage: "photo.on.rectangle")
                    .fontWeight(.semibold)
            }
            Button(action: onImport) {
                Label("Import from Files", systemImage: "plus.rectangle.on.folder")
                    .fontWeight(.semibold).padding(.horizontal, 20).padding(.vertical, 12)
                    .background(.mint, in: Capsule()).foregroundStyle(.black)
            }
            Button("Open VFR example", action: onExample).font(.footnote)
            if !store.items.isEmpty {
                Button("Browse library", action: onBrowse).foregroundStyle(.mint)
            }
        }
        .disabled(store.isImporting || store.isLoading)
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LibrarySheet: View {
    @Bindable var store: MediaLibraryStore
    @Binding var isPresented: Bool
    let canSelect: Bool
    let onSelect: (MediaItem) -> Void
    @State private var query = ""

    private var filteredItems: [MediaItem] {
        store.items.filter { $0.matchesLibraryQuery(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if store.items.isEmpty {
                    ContentUnavailableView("Library is empty", systemImage: "film.stack", description: Text("Import videos to build your local catalog."))
                } else if filteredItems.isEmpty {
                    ContentUnavailableView("No matching videos", systemImage: "magnifyingglass", description: Text("Try a different title or resolution."))
                } else {
                    ForEach(filteredItems) { item in
                        Button { onSelect(item) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "video.fill").foregroundStyle(.mint).frame(width: 28)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).lineLimit(1)
                                    HStack(spacing: 8) {
                                        if !item.details.isEmpty {
                                            Text(item.sourceMetadataVerified == true ? item.details : "Unverified · \(item.details)")
                                        }
                                        Text(item.imported, style: .date)
                                    }
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if item.id == store.selectedID {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSelect || store.isImporting)
                    }
                }
            }
            .searchable(text: $query, prompt: "Search videos")
            .navigationTitle("Library")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { isPresented = false } } }
        }
        .preferredColorScheme(.dark)
    }
}
