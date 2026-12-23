import SwiftUI

struct MenuView: View {
    @ObservedObject var store: Store
    @ObservedObject var login: LoginItem
    @State private var text = ""
    @State private var error = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 6) {
            if store.items.isEmpty {
                Text("Nothing running").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 18)
            } else if store.items.count > 8 {
                ScrollView { rows }.frame(height: 8 * 56)
            } else {
                rows
            }
            addField
            if !error.isEmpty {
                Text(error).font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
            }
        }
        .padding(8)
        .frame(width: 372)
        .onAppear { typing = true }
    }

    private var rows: some View {
        VStack(spacing: 0) { ForEach(store.sorted) { Row(item: $0, store: store) } }
    }

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus").foregroundStyle(.secondary)
            TextField("5m tea", text: $text)
                .textFieldStyle(.plain)
                .focused($typing)
                .onSubmit(add)
                .onChange(of: text) { error = "" }
            Menu {
                Toggle("Open at Login", isOn: Binding(get: { login.isOn }, set: { login.set($0) }))
                Divider()
                Button("Quit Timers") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Options")
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
    }

    private func add() {
        switch Parser.parse(text) {
        case .success(let entry):
            store.add(entry)
            text = ""
        case .failure(let problem):
            error = problem.message
        }
    }
}

private struct Row: View {
    let item: Item
    let store: Store

    var body: some View {
        HStack(spacing: 10) {
            leading.frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                Text(detail).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if item.ringing {
                Button("Snooze 5m") { store.snooze(item.id) }
                Button("Stop") { store.remove(item.id) }.buttonStyle(.borderedProminent).tint(.orange)
            } else {
                Text(Format.countdown(item.left(store.now)))
                    .font(.system(size: 20, weight: .medium)).monospacedDigit().fixedSize()
                    .foregroundStyle(item.held == nil ? .primary : .secondary)
                Button { store.remove(item.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 28).contentShape(.rect)
                }
                .buttonStyle(.plain).help("Cancel").accessibilityLabel("Cancel \(item.name)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 56)
        .background(item.ringing ? Color.orange.opacity(0.18) : .clear, in: .rect(cornerRadius: 9))
    }

    @ViewBuilder private var leading: some View {
        if item.kind == .timer && !item.ringing {
            let paused = item.held != nil
            Button { store.togglePause(item.id) } label: {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 3)
                    Circle().trim(from: 0, to: min(1, max(0, item.left(store.now) / max(1, item.total))))
                        .stroke(.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 11))
                }
                .padding(3).contentShape(.circle)
            }
            .buttonStyle(.plain).help(paused ? "Resume" : "Pause")
            .accessibilityLabel("\(paused ? "Resume" : "Pause") \(item.name)")
        } else {
            Image(systemName: item.ringing ? "bell.fill" : "bell").font(.system(size: 17)).foregroundStyle(.orange)
        }
    }

    private var detail: String {
        if item.ringing { return store.muted ? "Ringing silently" : "Ended at \(Format.time(item.end))" }
        if item.held != nil { return "Paused" }
        let time = Format.time(item.end, now: store.now)
        return item.kind == .timer ? "\(Format.length(item.total)), rings \(time)" : "Alarm at \(time)"
    }
}
