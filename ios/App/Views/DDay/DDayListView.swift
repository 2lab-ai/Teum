import SwiftUI
import TeumApple
import TeumCore

struct DDayListView: View {
    @Binding var deepLinkDDayID: UUID?
    @EnvironmentObject private var ddayManager: DDayManager
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var now = Date()
    @State private var adding = false
    @State private var editing: DDay?
    @State private var pendingDeletion: DDay?

    var body: some View {
        NavigationStack {
            Group {
                if ddayManager.ddays.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(ddayManager.ddays.sorted { $0.date < $1.date }) { date in
                            Button { editing = date } label: {
                                row(for: date)
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 16, leading: 22, bottom: 16, trailing: 22))
                            .listRowBackground(Color("backgroundPrimary"))
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { pendingDeletion = date } label: {
                                    Label("label_delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color("backgroundPrimary"))
            .navigationTitle(Text("tab_dday"))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { adding = true } label: {
                        Label("dday_create_button", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $adding) {
                DDayDetailView(dday: nil, onSave: { ddayManager.add($0) })
            }
            .sheet(item: $editing) { date in
                DDayDetailView(dday: date, onSave: { ddayManager.update($0) },
                               onDelete: { ddayManager.delete($0) })
            }
            .alert("label_delete", isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ), presenting: pendingDeletion) { date in
                Button("button_cancel", role: .cancel) {}
                Button("label_delete", role: .destructive) { ddayManager.delete(date) }
            } message: { date in
                Text(date.title)
            }
        }
        .onAppear { now = Date() }
        .onChange(of: phase) { _, value in if value == .active { now = Date() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in now = Date() }
        .onChange(of: deepLinkDDayID, initial: true) {
            guard let id = deepLinkDDayID else { return }
            deepLinkDDayID = nil
            if let date = ddayManager.ddays.first(where: { $0.id == id }) {
                editing = date
            }
        }
    }

    private var emptyState: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "flag")
                        .font(.system(size: 34, weight: .medium))
                        .frame(width: 86, height: 86)
                        .background(Color("backgroundSecondary"), in: Circle())
                        .accessibilityHidden(true)
                    VStack(spacing: 8) {
                        Text("dday_no_items")
                            .font(.title2.bold())
                        Text("dday_tap_to_create")
                            .foregroundStyle(Color("textSecondary"))
                    }
                    Button { adding = true } label: {
                        Label("dday_create_button", systemImage: "plus")
                            .font(.headline)
                            .padding(.horizontal, 25)
                            .frame(minHeight: 52)
                            .foregroundStyle(Color("backgroundPrimary"))
                            .background(Color("textPrimary"), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func row(for date: DDay) -> some View {
        let remaining = date.daysRemaining(from: now, grid: .onThisDevice)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 16))
        return HStack {
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    Text(date.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(date.date, format: .dateTime.year().month().day().weekday(.abbreviated))
                        .font(.subheadline)
                        .foregroundStyle(Color("textSecondary"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(DDay.label(daysRemaining: remaining))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Color("textPrimary"))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
