import SwiftUI

enum NavigationKey: String, CaseIterable, Identifiable {
    case up, down, left, right, select, back
    var id: Self { self }
    var label: String { rawValue.capitalized }
    var method: String { "Input." + label }
    var shortcut: KeyEquivalent {
        switch self {
        case .up: .upArrow
        case .down: .downArrow
        case .left: .leftArrow
        case .right: .rightArrow
        case .select: .return
        case .back: .delete
        }
    }
}

struct RemoteView: View {
    @ObservedObject var model: DeckModel
    @State private var text = ""
    private let radius: CGFloat = 61

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Remote").font(.system(size: 23, weight: .bold))
                    Spacer()
                    Menu {
                        Button("Kodi info") { model.send("Input.Info") }
                        Button("On-screen display") { model.send("Input.ShowOSD") }
                        Button("Toggle subtitles") { action("showsubtitles") }
                        Button("Next subtitle") { action("nextsubtitle") }
                        Button("Next audio track") { action("audionextlanguage") }
                        Divider()
                        Button("Open selected add-on") { model.send("Addons.ExecuteAddon", ["addonid": model.addon.id]) }
                            .disabled(!model.ready)
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).fixedSize().help("More Kodi controls")
                        .disabled(model.client == nil)
                }
                VStack(spacing: 15) {
                    ZStack {
                        Circle().fill(LinearGradient(colors: [Ink.raised, Ink.base], startPoint: .top, endPoint: .bottom))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.13)))
                        direction(.up, "chevron.up", 0, -radius)
                        direction(.down, "chevron.down", 0, radius)
                        direction(.left, "chevron.left", -radius, 0)
                        direction(.right, "chevron.right", radius, 0)
                        Button { model.send("Input.Select") } label: {
                            Text("OK").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.mint)
                                .frame(width: 64, height: 64)
                                .background(Ink.raised, in: Circle()).overlay(Circle().strokeBorder(Ink.line))
                        }.buttonStyle(.plain).accessibilityLabel("Select")
                    }.frame(width: 174, height: 174)
                    HStack {
                        control("Back", "arrow.uturn.backward") { model.send("Input.Back") }
                        control("Home", "house") { model.send("Input.Home") }
                        control("Menu", "list.bullet") { model.send("Input.ContextMenu") }
                    }
                }.disabled(model.client == nil).frame(maxWidth: .infinity)
                Divider()
                SmallHeading("Playback")
                VStack(spacing: 7) {
                    HStack {
                        control("Seek backward", "backward.fill") { action("stepback") }
                        control("Play or pause", "playpause.fill") { action("playpause") }
                        control("Seek forward", "forward.fill") { action("stepforward") }
                        control("Stop", "stop.fill") { action("stop") }
                    }
                    HStack {
                        control("Volume down", "speaker.minus") { action("volumedown") }
                        control("Mute", "speaker.slash") { model.send("Application.SetMute", ["mute": "toggle"]) }
                        control("Volume up", "speaker.plus") { action("volumeup") }
                    }
                }.disabled(model.client == nil)
                HStack {
                    Image(systemName: "keyboard").foregroundStyle(Ink.muted)
                    TextField("Type on TV", text: $text).textFieldStyle(.plain).onSubmit(sendText)
                    Button(action: sendText) { Image(systemName: "arrow.up.circle.fill") }
                        .buttonStyle(.plain).disabled(text.isEmpty).help("Send to Kodi’s open text field")
                }.padding(10).background(Ink.raised, in: RoundedRectangle(cornerRadius: 7))
                    .disabled(model.client == nil)
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    SmallHeading("On the TV")
                    Text(model.client == nil ? "Disconnected" : (model.focus.isEmpty ? "Connected to Kodi" : model.focus))
                        .font(.callout).foregroundStyle(Ink.muted).textSelection(.enabled)
                }
            }.padding(22)
        }.background(Ink.panel)
    }

    private func direction(_ key: NavigationKey, _ symbol: String, _ x: CGFloat, _ y: CGFloat) -> some View {
        Button { model.send(key.method) } label: {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                .frame(width: 42, height: 42).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(key.label).help(key.label).offset(x: x, y: y)
    }

    private func control(_ label: String, _ symbol: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(Ink.raised, in: RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private func action(_ name: String) { model.send("Input.ExecuteAction", ["action": name]) }
    private func sendText() {
        guard model.client != nil, !text.isEmpty else { return }
        model.send("Input.SendText", ["text": text, "done": true])
        text = ""
    }
}
