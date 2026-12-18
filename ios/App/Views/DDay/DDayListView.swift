//
//  DDayListView.swift
//  App
//

// App/Views/DDay/DDayListView.swift
import TeumApple
import TeumCore
import SwiftUI

struct DDayListView: View {
    @Binding var deepLinkDDayID: UUID?
    @EnvironmentObject var ddayManager: DDayManager
    @EnvironmentObject var languageManager: LanguageManager

    @State private var showingAddDDay = false

    // 네비게이션용 State
    @State private var isShowingDetail = false
    @State private var ddayToEdit: DDay?

    var body: some View {
        NavigationStack {
            ZStack {
                // 1) D-Day 리스트가 비어 있을 때
                if ddayManager.ddays.isEmpty {
                    // 배경을 검게 하고 싶으면 .background(Color.black) 등 지정 가능
                    VStack(spacing: 24) {
                        // 상단 아이콘
                        Image(systemName: "flag") // 시스템에서 제공하는 플라스크 아이콘
                            .font(.system(size: 64))
                            .foregroundColor(.secondary) // 보조 색상으로 표현

                        // 텍스트
                        VStack(spacing: 8) {
                            Text(NSLocalizedString("dday_no_items", comment: ""))
                                .font(.title2)
                                .fontWeight(.bold)

                            Text(NSLocalizedString("dday_tap_to_create", comment: ""))
                                .font(.body)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }

                        // 버튼
                        Button(action: { showingAddDDay = true }, label: {
                            Label(NSLocalizedString("dday_create_button", comment: ""), systemImage: "plus.circle.fill")
                                .font(.headline)
                                .padding()
                                .background(Color.accentColor)
                                .foregroundColor(.white)
                                .cornerRadius(12)
                        })
                    }
                    .padding()
                    .frame(maxWidth: 600) // iPad에서 너무 넓지 않도록 중앙에 적당히 고정
                }
                // 2) D-Day가 1개 이상일 때
                else {
                    List {
                        ForEach(ddayManager.ddays) { dday in
                            NavigationLink(
                                destination: DDayDetailView(
                                    dday: dday,
                                    onSave: { updatedDDay in
                                        ddayManager.update(updatedDDay)
                                    },
                                    onDelete: { ddayToDelete in
                                        ddayManager.delete(ddayToDelete)
                                    }
                                )
                            ) {
                                HStack {
                                    Text(dday.title)
                                    Spacer()
                                    Text(DDay.label(daysRemaining: dday.daysRemaining(from: Date(), grid: .onThisDevice)))
                                        .monospacedDigit()
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .onDelete { indices in
                            for index in indices where index < ddayManager.ddays.count {
                                ddayManager.delete(ddayManager.ddays[index])
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text("tab_dday"))
            // 오른쪽 상단 + 버튼
            .toolbar {
                // 리스트가 비어 있더라도 toolbar의 + 버튼을 쓰고 싶다면 여기도 유지
                Button(action: { showingAddDDay = true }, label: {
                    Image(systemName: "plus")
                })
            }
            // 새 D-Day 추가 시트
            .sheet(isPresented: $showingAddDDay) {
                DDayDetailView(dday: nil, onSave: { newDDay in
                    ddayManager.add(newDDay)
                }, onDelete: { _ in })
            }
            // 딥링크 처리
            .navigationDestination(isPresented: $isShowingDetail) {
                if let editDDay = ddayToEdit {
                    DDayDetailView(
                        dday: editDDay,
                        onSave: { updatedDDay in
                            ddayManager.update(updatedDDay)
                        },
                        onDelete: { ddayToDelete in
                            ddayManager.delete(ddayToDelete)
                        }
                    )
                }
            }
        }
        .onChange(of: deepLinkDDayID, initial: true) {
            guard let ddayID = deepLinkDDayID else { return }
            // Consume each widget tap, including a cold launch or a repeat of the same ID.
            deepLinkDDayID = nil
            if let foundDDay = ddayManager.ddays.first(where: { $0.id == ddayID }) {
                ddayToEdit = foundDDay
                isShowingDetail = true
            }
        }
    }
}
