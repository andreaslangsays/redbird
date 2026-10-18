import SwiftUI

struct RackPopupItem: Identifiable {
    let id: String
    let title: String
    let action: () -> Void
    init(_ title: String, id: String? = nil, action: @escaping () -> Void) {
        self.id = id ?? title; self.title = title; self.action = action
    }
}

struct RackPopupMenu: View {
    let title: String
    let width: CGFloat
    let items: [RackPopupItem]
    @State private var presented = false
    init(_ title: String, width: CGFloat = 110, items: [RackPopupItem]) {
        self.title = title; self.width = width; self.items = items
    }
    var body: some View {
        Button { presented.toggle() } label: { RackMenuLabel(title: title).frame(width: width) }
            .buttonStyle(.plain)
            .popover(isPresented: $presented, arrowEdge: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(items) { item in
                            if item.title.hasPrefix("──") {
                                Text(item.title)
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Color(white: 0.5))
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.top, 6)
                                    .padding(.bottom, 2)
                            } else {
                                Button { presented = false; item.action() } label: {
                                    Text(item.title)
                                        .font(.system(size: 11, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }.padding(6)
                }.frame(width: max(240, width), height: min(420, CGFloat(items.count) * 26 + 16)).background(RackDesign.graphite).foregroundStyle(Color(white: 0.9))
            }
    }
}
