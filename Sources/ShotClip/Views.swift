import AppKit
import SwiftUI

struct HistoryView: View {
    @ObservedObject var store: ShotStore
    let copy: (Shot) -> Void
    let openFolder: () -> Void

    @State private var loginEnabled = LoginItem.isEnabled
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if store.shots.isEmpty {
                ContentUnavailableView("No Screenshots Yet", systemImage: "camera.viewfinder",
                                       description: Text("Press ⌘⇧3 or ⌘⇧4. It's copied automatically."))
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10, pinnedViews: .sectionHeaders) {
                        ForEach(sections, id: \.day) { section in
                            Section {
                                ForEach(section.shots) { shot in
                                    ShotCell(shot: shot, copy: { copy(shot) }, trash: { store.trash(shot) })
                                }
                            } header: {
                                SectionHeader(day: section.day)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
            Divider()
            Text("Click to copy · Drag into any app · ⌃⌥V opens this")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 7)
        }
        .frame(width: 440, height: 520)
    }

    private var header: some View {
        HStack {
            Text("Screenshots").font(.headline)
            Text("\(store.shots.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Button(action: openFolder) { Image(systemName: "folder") }
                .buttonStyle(.borderless).help("Open screenshots folder")
            Menu {
                Toggle("Launch at Login", isOn: Binding(
                    get: { loginEnabled },
                    set: { LoginItem.set($0); loginEnabled = LoginItem.isEnabled }
                ))
                Divider()
                Button("Quit ShotClip") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private struct DaySection { let day: Date; let shots: [Shot] }

    private var sections: [DaySection] {
        let calendar = Calendar.current
        var result: [DaySection] = []
        var current: [Shot] = []
        var currentDay: Date?
        for shot in store.shots { // already newest first
            let day = calendar.startOfDay(for: shot.date)
            if day != currentDay, let d = currentDay {
                result.append(DaySection(day: d, shots: current))
                current = []
            }
            currentDay = day
            current.append(shot)
        }
        if let d = currentDay { result.append(DaySection(day: d, shots: current)) }
        return result
    }
}

private struct SectionHeader: View {
    let day: Date

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .background(.bar)
    }

    private var title: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        let sameYear = calendar.isDate(day, equalTo: .now, toGranularity: .year)
        return sameYear
            ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : day.formatted(.dateTime.day().month(.wide).year())
    }
}

private struct ShotCell: View {
    let shot: Shot
    let copy: () -> Void
    let trash: () -> Void

    @State private var image: CGImage?
    @State private var hovering = false
    @State private var flashed = false

    var body: some View {
        VStack(spacing: 4) {
            Color.clear
                .frame(height: 84)
                .overlay {
                    if let image {
                        Image(decorative: image, scale: 2).resizable().scaledToFill()
                    } else {
                        Rectangle().fill(.quaternary)
                    }
                }
                .overlay {
                    if flashed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.white, Color.accentColor)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(hovering ? Color.accentColor : Color.primary.opacity(0.1),
                                      lineWidth: hovering ? 2 : 1)
                )
                .scaleEffect(hovering ? 1.03 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)

            Text(shot.date, format: .dateTime.hour().minute())
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            withAnimation(.spring(duration: 0.25)) { flashed = true }
            copy()
        }
        .onDrag { NSItemProvider(contentsOf: shot.url) ?? NSItemProvider() }
        .contextMenu {
            Button("Copy", action: copy)
            Button("Open") { NSWorkspace.shared.open(shot.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([shot.url]) }
            Divider()
            Button("Move to Trash", role: .destructive, action: trash)
        }
        .help(shot.url.lastPathComponent)
        .task(id: shot.url) {
            if let hit = Thumbnails.cached(shot.url) { image = hit; return }
            image = await Thumbnails.load(shot.url)
        }
    }
}

struct ToastView: View {
    let image: CGImage?
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            Label(text, systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.system(size: 13, weight: .medium))
                .symbolRenderingMode(.multicolor)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        .padding(10) // room for the shadow
        .fixedSize()
    }
}
