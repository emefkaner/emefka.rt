import SwiftUI
import UIKit

/// Erster Start: Zugriff auf die Fotos erbitten.
struct OnboardingView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Spacer(minLength: 40)
                DoubleCat()
                    .frame(width: 160, height: 160)
                    .shadow(color: .black.opacity(0.12), radius: 14, y: 8)
                Text("Jahr für Jahr aufräumen.")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("Blättere durch deine Fotos wie durch ein Buch: Monat für Monat, Tag für Tag. Was du nicht brauchst, wischst du nach rechts – gelöscht wird erst, wenn du es bestätigst.")
                    .foregroundStyle(Theme.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)

                if store.access == .denied {
                    Text("DUBLICAT hat keinen Zugriff auf deine Fotos. Erlaube ihn in den Einstellungen.")
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .padding()
                        .background(Theme.fav.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Label("Einstellungen öffnen", systemImage: "gear").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Button {
                        Task { await store.requestAccess() }
                    } label: {
                        Label("Fotos-Mediathek öffnen", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                Text("Alles passiert auf diesem Gerät. Kein Upload, kein Konto, keine Werbung.")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink3)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 440)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}

/// Startseite: das Regal mit dem Jahresrad, Aufraeumen, An diesem Tag, eigene Fotobuecher.
struct ShelfView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @State private var showSettings = false
    @State private var editor: FlipbookEditorTarget?

    private var wide: Bool { hSize == .regular && vSize == .regular }

    var body: some View {
        Group {
            if wide {
                // iPhone Duo aufgeklappt: links das Jahresrad, rechts der Rest; die Luecke liegt auf dem Falz.
                HStack(alignment: .top, spacing: Theme.foldGap) {
                    ScrollView { VStack(alignment: .leading, spacing: 18) { header; yearWheel } .padding(16) }
                    ScrollView { VStack(alignment: .leading, spacing: 18) { cleanupCard; onThisDay; ownBooks } .padding(16) }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        cleanupCard
                        yearWheel
                        onThisDay
                        ownBooks
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await store.reload() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $editor) { FlipbookEditor(target: $0) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            DoubleCat(back: .white, front: .white, face: Theme.accent, background: Theme.accent)
                .frame(width: 36, height: 36)
            Text("DUBLICAT")
                .font(.system(size: 26, weight: .heavy, design: .rounded))
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.ink2)
                    .frame(width: 40, height: 40)
                    .background(Theme.card, in: Circle())
            }
            .accessibilityLabel("Einstellungen und Verlauf")
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var cleanupCard: some View {
        if store.loading {
            ProgressView("Mediathek wird gelesen…").frame(maxWidth: .infinity).padding(40)
        } else if let month = store.suggestedMonth {
            Button {
                store.cleanup = CleanupTarget(monthKey: month.id)
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Aufräumen").font(.footnote.weight(.heavy)).foregroundStyle(Theme.accent)
                            Text(Day.monthTitle(month.id)).font(.system(size: 24, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.ink)
                            Text(Format.count(month.items.count, "unsortiertes Foto", "unsortierte Fotos")).font(.subheadline).foregroundStyle(Theme.ink2)
                        }
                        Spacer()
                        Image(systemName: "sparkles").font(.title).foregroundStyle(Theme.accent)
                    }
                    HStack(spacing: -14) {
                        ForEach(Array(month.items.prefix(6).enumerated()), id: \.element.id) { i, item in
                            AssetThumb(item: item, side: 70)
                                .frame(width: 54, height: 54)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.card, lineWidth: 3))
                                .rotationEffect(.degrees(Double(i - 2) * 4))
                                .zIndex(Double(-i))
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet den Monat zum Aufräumen")
        } else if !store.items.isEmpty {
            HStack {
                Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(Theme.keep)
                Text("Alles aufgeräumt. Neue Fotos erscheinen hier.").foregroundStyle(Theme.ink2)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }

    private var yearWheel: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Deine Jahre")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(store.years, id: \.self) { year in
                        let kind = BookKind.year(year)
                        Button { store.openBook = kind } label: {
                            BookCover(kind: kind, subtitle: Format.count(store.items(inYear: year).count, "Foto", "Fotos"))
                                .frame(width: 190, height: 260)
                        }
                        .buttonStyle(.plain)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .rotation3DEffect(.degrees(phase.value * -38), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                                .scaleEffect(1 - abs(phase.value) * 0.16)
                                .opacity(1 - abs(phase.value) * 0.35)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 60, for: .scrollContent)
            .frame(height: 290)
        }
    }

    @ViewBuilder
    private var onThisDay: some View {
        let list = store.onThisDay
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("An diesem Tag")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(list.prefix(30).enumerated()), id: \.element.id) { i, item in
                            Button { store.viewer = ViewerTarget(items: list, start: i) } label: {
                                AssetThumb(item: item, side: 120)
                                    .frame(width: 96, height: 128)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(alignment: .bottomLeading) {
                                        Text(String(item.year)).font(.caption.weight(.heavy)).foregroundStyle(.white)
                                            .shadow(radius: 2).padding(6)
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Foto von \(Format.date(item.date))")
                        }
                    }
                }
            }
        }
    }

    private var ownBooks: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Eigene Fotobücher")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    Button { editor = FlipbookEditorTarget(book: nil) } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.title2.weight(.bold))
                            Text("Neues Buch").font(.footnote.weight(.semibold))
                        }
                        .foregroundStyle(Theme.accent)
                        .frame(width: 120, height: 160)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
                    }
                    .buttonStyle(.plain)
                    ForEach(store.flipbooks) { book in
                        let kind = BookKind.flipbook(book.id)
                        Button { store.openBook = kind } label: {
                            BookCover(kind: kind, subtitle: Format.count(book.ids.count, "Foto", "Fotos"))
                                .frame(width: 120, height: 160)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Fotos ändern", systemImage: "photo.stack") { editor = FlipbookEditorTarget(book: book) }
                            Button("Löschen", systemImage: "trash", role: .destructive) { store.deleteFlipbook(book.id) }
                        }
                    }
                }
            }
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.footnote.weight(.heavy))
            .tracking(1)
            .foregroundStyle(Theme.ink3)
    }
}

/// Ein Buchdeckel mit Ruecken, Titelbild und Titel.
struct BookCover: View {
    let kind: BookKind
    let subtitle: String
    @Environment(AppStore.self) private var store

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: w * 0.06, style: .continuous)
                    .fill(Theme.accent)
                if let cover = store.cover(for: kind) {
                    AssetThumb(item: cover, side: w)
                        .padding(.leading, w * 0.1)
                        .padding([.top, .trailing], w * 0.06)
                        .padding(.bottom, w * 0.34)
                        .clipShape(RoundedRectangle(cornerRadius: w * 0.04, style: .continuous))
                        .padding(.leading, w * 0.0)
                }
                // Buchruecken
                LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.05), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: w * 0.1)
                    .clipShape(RoundedRectangle(cornerRadius: w * 0.06, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.title(for: kind))
                        .font(.system(size: w * 0.13, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(subtitle).font(.system(size: max(10, w * 0.065), weight: .semibold)).opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(.leading, w * 0.14)
                .padding(.bottom, w * 0.08)
                if case .year(let y) = kind, isYearCleaned(y) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: w * 0.14))
                        .foregroundStyle(Theme.fav)
                        .padding(w * 0.06)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .shadow(color: .black.opacity(0.22), radius: 10, x: 4, y: 8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(store.title(for: kind)), \(subtitle)")
    }

    private func isYearCleaned(_ year: Int) -> Bool {
        let list = store.items(inYear: year)
        return !list.isEmpty && store.unsortedCount(list) == 0
    }
}
