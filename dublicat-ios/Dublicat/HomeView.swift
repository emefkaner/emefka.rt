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
                Text("Doppelt? Weg damit.")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("Wische durch deine Fotos und Videos: links ins Archiv, rechts behalten, doppelt tippen für Favoriten. Danach leerst du das Archiv mit einem Tipp.")
                    .foregroundStyle(Theme.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)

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

                Text("Deine Fotos verlassen dieses Gerät nicht. Kein Upload, kein Konto, keine Werbung.")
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

/// Startseite: Fortschritt, Sammlungen, Monate.
struct HomeView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if store.loading {
                    ProgressView("Mediathek wird gelesen…").frame(maxWidth: .infinity).padding(40)
                } else {
                    summary
                    if store.access == .limited { limitedNote }
                    sectionTitle("Sammlungen")
                    collections
                    similarButton
                    sectionTitle("Nach Monat")
                    months
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await store.reload() }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(spacing: 10) {
            DoubleCat(back: .white, front: .white, face: Theme.accent, background: Theme.accent)
                .frame(width: 36, height: 36)
            Text("DUBLICAT")
                .font(.system(size: 26, weight: .heavy, design: .rounded))
            Spacer()
            Button { store.tab = .stats } label: {
                Label("\(store.streak)", systemImage: "flame.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Theme.card, in: Capsule())
            }
            .accessibilityLabel("Serie: \(store.streak) Tage")
            GoalRing(value: store.today, goal: store.stats.goal)
        }
        .padding(.top, 8)
    }

    private var summary: some View {
        let total = store.items.count
        let open = store.unsortedCount
        return VStack(alignment: .leading, spacing: 6) {
            Text(open.formatted())
                .font(.system(size: 34, weight: .heavy, design: .rounded))
            Text("noch zu sortieren · \((total - open).formatted()) von \(total.formatted()) erledigt")
                .foregroundStyle(Theme.ink2)
            ProgressBar(value: total > 0 ? Double(total - open) / Double(total) : 0)
                .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var limitedNote: some View {
        HStack {
            Text("Du hast nur ausgewählte Fotos freigegeben.").font(.callout)
            Spacer()
            Button("Auswahl ändern") { Library.shared.presentLimitedPicker() }
                .font(.callout.weight(.semibold))
        }
        .padding(12)
        .background(Theme.fav.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.footnote.weight(.heavy))
            .tracking(1)
            .foregroundStyle(Theme.ink3)
            .padding(.top, 10)
    }

    private var collections: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(store.collections) { c in
                let open = c.items.reduce(0) { $0 + (store.isUnsorted($1) ? 1 : 0) }
                Button {
                    store.startSwipe(c.title, c.items, shuffle: c.shuffle)
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: c.symbol)
                            .font(.title3)
                            .foregroundStyle(c.tint)
                            .frame(width: 38, height: 38)
                            .background(c.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.title).font(.headline).foregroundStyle(Theme.ink)
                            Text(open > 0 ? "\(open.formatted()) offen" : (c.items.isEmpty ? "keine vorhanden" : "alles erledigt ✓"))
                                .font(.footnote)
                                .foregroundStyle(Theme.ink3)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
                    .card()
                }
                .buttonStyle(.plain)
                .disabled(open == 0)
                .opacity(open == 0 ? 0.5 : 1)
            }
        }
    }

    private var similarButton: some View {
        Button {
            Task { await store.findSimilar() }
        } label: {
            HStack(spacing: 12) {
                DoubleCat(face: Theme.card)
                    .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ähnliche und Duplikate").font(.headline).foregroundStyle(Theme.ink)
                    Text("Serienbilder nebeneinander vergleichen").font(.footnote).foregroundStyle(Theme.ink3)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.ink3)
            }
            .padding(14)
            .card()
        }
        .buttonStyle(.plain)
        .disabled(store.similarProgress != nil)
    }

    private var months: some View {
        let groups = store.monthGroups
        let years = Dictionary(grouping: groups) { Calendar.current.component(.year, from: $0.date) }
        return ForEach(years.keys.sorted(by: >), id: \.self) { year in
            VStack(alignment: .leading, spacing: 8) {
                Text(String(year))
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .padding(.top, 8)
                ForEach(years[year] ?? []) { m in
                    MonthRow(group: m)
                }
            }
        }
    }
}

struct MonthRow: View {
    let group: MonthGroup
    @Environment(AppStore.self) private var store

    var body: some View {
        let done = group.items.reduce(0) { $0 + (store.isUnsorted($1) ? 0 : 1) }
        let p = Double(done) / Double(max(group.items.count, 1))
        Button {
            store.startSwipe("\(Format.month(group.date)) \(Calendar.current.component(.year, from: group.date))", group.items)
        } label: {
            HStack(spacing: 12) {
                if let first = group.items.first {
                    AssetThumb(item: first, side: 60)
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(Format.month(group.date)).font(.headline).foregroundStyle(Theme.ink)
                    Text(Format.count(group.items.count, "Medium", "Medien")).font(.footnote).foregroundStyle(Theme.ink3)
                    ProgressBar(value: p)
                }
                Text(done == group.items.count ? "✓" : "\(Int(p * 100)) %")
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(done == group.items.count ? Theme.keep : Theme.ink3)
                    .frame(minWidth: 42, alignment: .trailing)
            }
            .padding(10)
            .card()
        }
        .buttonStyle(.plain)
    }
}
